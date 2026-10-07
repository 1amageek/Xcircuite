import DesignFlowKernel
import ElectricalSignoffCore
import Foundation
import CryptoKit
import LayoutCore
import LayoutIO
import LayoutTech
import PhysicalDesignCore
import Testing
import ToolQualification
@testable import Xcircuite

@Suite("Electrical standard layout import")
struct ElectricalStandardLayoutImportTests {
    @Test("checked-in DEF and LEF fixtures produce a canonical snapshot", .timeLimit(.minutes(1)))
    func importsCheckedInStandardFixtures() async throws {
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "electrical-standard-fixture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try materializeStandardLayoutFixtures(
            named: ["layout.def", "technology.lef", "layer-map.json"],
            in: root
        )
        let originalSources = try Dictionary(uniqueKeysWithValues:
            ["layout.def", "technology.lef", "layer-map.json"].map {
                ($0, try Data(contentsOf: root.appending(path: $0)))
            })
        let runID = "electrical-standard-fixture-run"
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let context = try await makeContext(runID: runID, store: store)

        let executor = ElectricalStandardLayoutImportFlowStageExecutor(
            layoutInput: .path("layout.def"),
            layoutFormat: .def,
            technologyInput: .path("technology.lef"),
            technologyFormat: .lef,
            technologyLayerMappingInput: .path("layer-map.json"),
            topCellName: "top"
        )
        let result = try await executor.execute(
            stage: FlowStageDefinition(
                stageID: "electrical-signoff.standard-layout-import",
                displayName: "Standard layout import"
            ),
            context: context
        )

        #expect(result.status == .succeeded, "\(result.diagnostics)")
        #expect(result.artifacts.count == 2)
        #expect(Set(result.artifacts.map(\.logicalID)) == [
            "electrical-standard-layout-input-manifest", "electrical-standard-physical-snapshot",
        ])
        let writerProducer = try #require(result.artifacts.first?.producer)
        #expect(writerProducer.kind == .engine)
        #expect(writerProducer.identifier == executor.toolID)
        #expect(writerProducer.version == "1.0.0")
        #expect(writerProducer.build == nil)
        for output in result.artifacts {
            #expect(output.role == .output && output.producer == writerProducer)
            let bytes = try await store.verifiedData(for: output)
            let persistedBytes = try Data(contentsOf: root.appending(path: output.path))
            #expect(bytes == persistedBytes)
            #expect(output.byteCount == UInt64(bytes.count))
            #expect(output.digest.hexadecimalValue == SHA256.hash(data: bytes)
                .map { String(format: "%02x", $0) }.joined())
        }
        let manifestReference = try #require(result.artifacts.first {
            $0.artifactID == "electrical-standard-layout-input-manifest"
        })
        let manifest = try JSONDecoder().decode(
            ElectricalSignoffInputArtifactManifest.self,
            from: try await store.read(from: manifestReference.path)
        )
        try manifest.validate()
        #expect(manifest.runID == context.runID && manifest.stageID == executor.stageID)
        #expect(manifest.inputArtifacts.count == 3)
        for input in manifest.inputArtifacts {
            let originalBytes = try #require(originalSources[input.path])
            #expect(try await store.verifiedData(for: input) == originalBytes)
        }
        #expect(manifest.inputArtifacts.contains {
            $0.format == .def && $0.digest.hexadecimalValue.count == 64
        })
        #expect(manifest.inputArtifacts.contains {
            $0.format == .lef && $0.digest.hexadecimalValue.count == 64
        })
        #expect(manifest.inputArtifacts.contains { $0.path == "layer-map.json" && $0.format == .json })

        let snapshotReference = try #require(result.artifacts.first {
            $0.artifactID == "electrical-standard-physical-snapshot"
        })
        let snapshot = try PhysicalDesignJSONCodec().decode(
            PhysicalDesignSnapshot.self,
            from: try await store.read(from: snapshotReference.path)
        )
        #expect(snapshot.topCell == "top")
        #expect(snapshot.routes.count == 1)
        #expect(snapshot.routes.first?.netID == "VDD")
        for (path, bytes) in originalSources {
            #expect(try Data(contentsOf: root.appending(path: path)) == bytes)
        }
    }

    @Test("LEF technology without an explicit layer map is blocked", .timeLimit(.minutes(1)))
    func blocksLEFWithoutLayerMapping() async throws {
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "electrical-standard-lef-blocked-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try materializeStandardLayoutFixtures(
            named: ["layout.def", "technology.lef"],
            in: root
        )
        let runID = "electrical-standard-lef-blocked-run"
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let context = try await makeContext(runID: runID, store: store)

        let executor = ElectricalStandardLayoutImportFlowStageExecutor(
            layoutInput: .path("layout.def"),
            layoutFormat: .def,
            technologyInput: .path("technology.lef"),
            technologyFormat: .lef,
            topCellName: "top"
        )
        let result = try await executor.execute(
            stage: FlowStageDefinition(
                stageID: "electrical-signoff.standard-layout-import",
                displayName: "Standard layout import"
            ),
            context: context
        )

        #expect(result.status == .blocked)
        #expect(result.diagnostics.first?.code == "ELECTRICAL_STANDARD_LAYOUT_IMPORT_BLOCKED")
        #expect(result.diagnostics.first?.message.contains("GDS layer mapping") == true)
    }

    @Test("DEF routed connectivity becomes a digest-bearing physical snapshot", .timeLimit(.minutes(1)))
    func importsDEFConnectivity() async throws {
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "electrical-standard-layout-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Self.routedDEF.write(to: root.appending(path: "layout.def"), atomically: true, encoding: .utf8)
        try materializeStandardLayoutFixtures(named: ["technology.lef", "layer-map.json"], in: root)
        let runID = "electrical-standard-layout-run"
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let context = try await makeContext(runID: runID, store: store)
        let executor = ElectricalStandardLayoutImportFlowStageExecutor(
            layoutInput: .path("layout.def"),
            layoutFormat: .def,
            technologyInput: .path("technology.lef"),
            technologyLayerMappingInput: .path("layer-map.json"),
            topCellName: "top"
        )
        let result = try await executor.execute(
            stage: FlowStageDefinition(
                stageID: "electrical-signoff.standard-layout-import",
                displayName: "Standard layout import"
            ),
            context: context
        )

        #expect(result.status == .succeeded)
        let manifestReference = try #require(result.artifacts.first {
            $0.artifactID == "electrical-standard-layout-input-manifest"
        })
        let manifest = try JSONDecoder().decode(
            ElectricalSignoffInputArtifactManifest.self,
            from: try await store.read(from: manifestReference.path)
        )
        try manifest.validate()
        #expect(manifest.inputArtifacts.count == 3)
        let reference = try #require(result.artifacts.first { $0.artifactID == "electrical-standard-physical-snapshot" })
        #expect(reference.digest.hexadecimalValue.count == 64)
        #expect(reference.byteCount > 0)
        let snapshot = try PhysicalDesignJSONCodec().decode(
            PhysicalDesignSnapshot.self,
            from: try await store.read(from: reference.path)
        )
        #expect(snapshot.topCell == "top")
        #expect(snapshot.nets.map { $0.id } == ["VDD"])
        #expect(snapshot.routes.count == 1)
        #expect(snapshot.routes.first?.netID == "VDD")
        #expect(snapshot.routes.first?.segments.first?.layer == 1)
        #expect(snapshot.routes.first?.segments.first?.widthDBU == 140)
    }

    @Test("layout geometry without electrical connectivity is blocked", .timeLimit(.minutes(1)))
    func blocksUnconnectedGeometry() async throws {
        let top = LayoutCell(
            name: "TOP",
            shapes: [LayoutShape(
                layer: LayoutLayerID(name: "M1", purpose: "drawing"),
                geometry: .rect(LayoutRect(
                    origin: .zero,
                    size: LayoutSize(width: 1, height: 1)
                ))
            )]
        )
        let document = LayoutDocument(name: "unconnected", cells: [top], topCellID: top.id)

        #expect(throws: ElectricalStandardLayoutImportError.self) {
            try ElectricalStandardLayoutSnapshotBuilder().build(
                document: document,
                technology: .standard(),
                sourceFormat: "gds"
            )
        }
    }

    @Test("GDSII and OASIS geometry can be paired with explicit DEF connectivity", .timeLimit(.minutes(1)))
    func importsGeometryWithExplicitConnectivity() async throws {
        for (format, extensionName) in [(LayoutFileFormat.gds, "gds"), (LayoutFileFormat.oasis, "oas")] {
            let root = URL(filePath: NSTemporaryDirectory()).appending(path: "electrical-standard-\(extensionName)-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let geometryTop = LayoutCell(
                name: "top",
                shapes: [
                    LayoutShape(
                        layer: LayoutLayerID(name: "M1", purpose: "drawing"),
                        geometry: .rect(
                            LayoutRect(
                                origin: .zero,
                                size: LayoutSize(width: 1, height: 1)
                            )
                        )
                    )
                ]
            )
            let geometryDocument = LayoutDocument(
                name: "geometry",
                cells: [geometryTop],
                topCellID: geometryTop.id
            )
            let geometryURL = root.appending(path: "layout.\(extensionName)")
            try MaskDataFormatConverter(tech: .standard()).exportDocument(
                geometryDocument,
                to: geometryURL,
                format: format
            )
            try Self.routedDEF.write(
                to: root.appending(path: "connectivity.def"),
                atomically: true,
                encoding: .utf8
            )
            try materializeStandardLayoutFixtures(named: ["technology.lef", "layer-map.json"], in: root)
            let runID = "electrical-standard-\(extensionName)-run"
            let store = try XcircuiteWorkspaceStore(projectRoot: root)
            let context = try await makeContext(runID: runID, store: store)

            let executor = ElectricalStandardLayoutImportFlowStageExecutor(
                layoutInput: .path("layout.\(extensionName)"),
                layoutFormat: format,
                technologyInput: .path("technology.lef"),
                technologyLayerMappingInput: .path("layer-map.json"),
                connectivityInput: .path("connectivity.def"),
                connectivityFormat: .def,
                topCellName: "top"
            )
            let result = try await executor.execute(
                stage: FlowStageDefinition(
                    stageID: "electrical-signoff.standard-layout-import",
                    displayName: "Standard layout import"
                ),
                context: context
            )

            #expect(result.status == .succeeded)
            let manifestReference = try #require(result.artifacts.first {
                $0.artifactID == "electrical-standard-layout-input-manifest"
            })
            let manifest = try JSONDecoder().decode(
                ElectricalSignoffInputArtifactManifest.self,
                from: try await store.read(from: manifestReference.path)
            )
            try manifest.validate()
            #expect(manifest.inputArtifacts.count == 4)
            #expect(result.artifacts.contains { $0.artifactID == "electrical-standard-physical-snapshot" })
        }
    }

    @Test("default DEF width requires actual preferred source WIDTH", .timeLimit(.minutes(1)),
          arguments: ["injected", "missing-width", "different-minimum"])
    func rejectsUnknownOrMismatchedPreferredWidth(scenario: String) async throws {
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "electrical-default-width-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { do { try FileManager.default.removeItem(at: root) } catch { Issue.record("Fixture cleanup failed: \(error)") } }
        try Self.routedDEF.write(to: root.appending(path: "layout.def"), atomically: true, encoding: .utf8)
        try materializeStandardLayoutFixtures(named: ["technology.lef", "layer-map.json"], in: root)
        let techURL = root.appending(path: "technology.lef")
        var text = try String(contentsOf: techURL, encoding: .utf8)
        if scenario == "missing-width" { text = text.replacingOccurrences(of: "WIDTH 0.14 ;", with: "") }
        if scenario == "different-minimum" { text = text.replacingOccurrences(of: "WIDTH 0.14 ;", with: "WIDTH 0.14 ; MINWIDTH 0.1 ;") }
        try text.write(to: techURL, atomically: true, encoding: .utf8)
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let context = try await makeContext(runID: "width-refusal", store: store)
        let executor = ElectricalStandardLayoutImportFlowStageExecutor(
            layoutInput: .path("layout.def"), layoutFormat: .def,
            technologyInput: scenario == "injected" ? nil : .path("technology.lef"),
            technologyLayerMappingInput: scenario == "injected" ? nil : .path("layer-map.json"),
            technology: scenario == "injected" ? .standard() : nil)
        let result = try await executor.execute(stage: .init(stageID: executor.stageID, displayName: "Import"), context: context)
        #expect(result.status == .blocked && result.artifacts.isEmpty)
        #expect(result.gates.count == 1 && result.gates[0].status == .blocked)
        #expect(result.diagnostics.first?.code == "ELECTRICAL_STANDARD_LAYOUT_IMPORT_BLOCKED")
        #expect(result.diagnostics.first?.message.contains("preferred WIDTH") == true)
    }

    @Test("distinct technology and cell purposes preserve one exact source identity", .timeLimit(.minutes(1)))
    func exactContentCanServeDistinctPurposes() async throws {
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "shared-lef-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { do { try FileManager.default.removeItem(at: root) } catch { Issue.record("Fixture cleanup failed: \(error)") } }
        try materializeStandardLayoutFixtures(named: ["layout.def", "technology.lef", "layer-map.json"], in: root)
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let context = try await makeContext(runID: "shared-source", store: store)
        let shared = try await store.makeArtifactBinding(forProjectRelativePath: "technology.lef", logicalID: "selected-lef",
            role: .input, kind: .technology, format: .lef)
        let specification = XcircuiteFlowStageExecutorSpec.electricalStandardLayoutImport(.init(
            layoutInput: .path("layout.def"), layoutFormat: .def, technologyInput: .artifact(shared),
            technologyLayerMappingInput: .path("layer-map.json"), standardCellLibraryInput: .artifact(shared)))
        let decoded = try JSONDecoder().decode(XcircuiteFlowStageExecutorSpec.self, from: JSONEncoder().encode(specification))
        #expect(decoded == specification)
        let executor = try decoded.makeExecutor(projectRoot: root)
        let result = try await executor.execute(stage: .init(stageID: executor.stageID, displayName: "Import"), context: context)
        #expect(result.status == .succeeded, "\(result.diagnostics)")
        let output = try #require(result.artifacts.first { $0.logicalID == "electrical-standard-layout-input-manifest" })
        let manifest = try JSONDecoder().decode(ElectricalSignoffInputArtifactManifest.self, from: await store.loadArtifactContent(for: output))
        try manifest.validate()
        let purposes = manifest.inputArtifacts.filter { $0.reference == shared.reference }
        #expect(purposes.count == 2)
        #expect(Set(purposes.map(\.logicalID)) == ["electrical-standard-technology-input", "electrical-standard-cell-library-input"])
        #expect(purposes.allSatisfy { $0.availability == shared.availability && $0.producer == shared.producer })
    }

    @Test("connected DEF cells require exact retained master and pin sources", .timeLimit(.minutes(1)),
          arguments: ["missing", "master", "pin", "digest"])
    func rejectsUnboundCellSources(scenario: String) async throws {
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "unbound-cell-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { do { try FileManager.default.removeItem(at: root) } catch { Issue.record("Fixture cleanup failed: \(error)") } }
        let def = """
        VERSION 5.8 ; DESIGN top ; UNITS DISTANCE MICRONS 1000 ;
        COMPONENTS 1 ; - X M + PLACED ( 0 0 ) N ; END COMPONENTS
        NETS 1 ; - N ( X A ) + ROUTED M1 ( 100 200 ) ( 900 200 ) ; END NETS
        END DESIGN
        """
        try Data(def.utf8).write(to: root.appending(path: "layout.def"))
        try materializeStandardLayoutFixtures(named: ["technology.lef", "layer-map.json"], in: root)
        let cells = """
        VERSION 5.8 ; UNITS DATABASE MICRONS 1000 ; END UNITS
        MACRO M CLASS CORE ; SIZE 1 BY 1 ;
          PIN Z DIRECTION INPUT ; USE SIGNAL ; PORT LAYER M1 ; RECT 0 0 0.4 0.4 ; END END Z
        END M END LIBRARY
        """
        try Data(cells.utf8).write(to: root.appending(path: "cells.lef"))
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let context = try await makeContext(runID: "source-rejection", store: store)
        let input: XcircuiteFlowInputReference?
        if scenario == "missing" { input = nil }
        else if scenario == "master" { input = .path("technology.lef") }
        else if scenario == "digest" {
            let expected = try await store.makeArtifactBinding(forProjectRelativePath: "cells.lef", logicalID: "selected-cells",
                role: .input, kind: .technology, format: .lef)
            try Data((cells + "\n# altered\n").utf8).write(to: root.appending(path: "cells.lef"))
            input = .artifact(expected)
        } else { input = .path("cells.lef") }
        let executor = ElectricalStandardLayoutImportFlowStageExecutor(layoutInput: .path("layout.def"), layoutFormat: .def,
            technologyInput: .path("technology.lef"), technologyLayerMappingInput: .path("layer-map.json"),
            standardCellLibraryInput: input, topCellName: "top")
        let result = try await executor.execute(stage: .init(stageID: executor.stageID, displayName: "Import"), context: context)
        let expectedCodes = ["missing": "ELECTRICAL_STANDARD_CELL_LIBRARY_REQUIRED",
            "master": "ELECTRICAL_STANDARD_CELL_MASTER_UNRESOLVED", "pin": "ELECTRICAL_STANDARD_TERMINAL_UNRESOLVED",
            "digest": "ELECTRICAL_STANDARD_LAYOUT_IMPORT_FAILED"]
        #expect(result.status == (scenario == "digest" ? .failed : .blocked))
        #expect(result.diagnostics.first?.code == expectedCodes[scenario])
        #expect(result.gates.first?.status == (scenario == "digest" ? .failed : .blocked))
        #expect(result.artifacts.isEmpty)
        let ledger = try await store.loadRunLedger(runID: "source-rejection")
        #expect(!ledger.artifacts.contains { $0.logicalID == "electrical-standard-physical-snapshot" })
    }

    private func makeContext(
        runID: String,
        store: XcircuiteWorkspaceStore
    ) async throws -> FlowExecutionContext {
        try await store.createWorkspace()
        _ = try await prepareTestRun(runID: runID, store: store)
        let manifest = try await store.loadManifest()
        return FlowExecutionContext(
            workspaceID: try FlowWorkspaceID(rawValue: manifest.identity.projectID),
            runID: runID,
            infrastructure: store,
            toolRegistry: ToolRegistry(),
            healthResults: [:]
        )
    }

    private func materializeStandardLayoutFixtures(
        named fileNames: [String],
        in destination: URL
    ) throws {
        let fixtureRoot = try #require(Bundle.module.url(
            forResource: "StandardLayout",
            withExtension: nil,
            subdirectory: "Fixtures/ElectricalSignoff"
        ))
        for fileName in fileNames {
            let data = try Data(contentsOf: fixtureRoot.appending(path: fileName))
            try data.write(to: destination.appending(path: fileName), options: .atomic)
        }
    }

    private static let routedDEF = """
    VERSION 5.8 ;
    DESIGN top ;
    UNITS DISTANCE MICRONS 1000 ;
    PINS 1 ;
      - VDD + NET VDD + DIRECTION INPUT + USE POWER
        + LAYER M1 ( -50 -50 ) ( 50 50 ) + PLACED ( 100 200 ) N ;
    END PINS
    NETS 1 ;
      - VDD ( PIN VDD ) + USE POWER + ROUTED M1 ( 100 200 ) ( 900 200 ) ;
    END NETS
    END DESIGN
    """
}
