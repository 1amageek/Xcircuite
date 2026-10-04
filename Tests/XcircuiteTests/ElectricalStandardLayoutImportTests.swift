import DesignFlowKernel
import ElectricalSignoffCore
import Foundation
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
        let manifestReference = try #require(result.artifacts.first {
            $0.artifactID == "electrical-standard-layout-input-manifest"
        })
        let manifest = try JSONDecoder().decode(
            ElectricalSignoffInputArtifactManifest.self,
            from: try await store.read(from: manifestReference.path)
        )
        try manifest.validate()
        #expect(manifest.inputArtifacts.count == 3)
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
    NETS 1 ;
      - VDD ( PIN VDD ) + USE POWER + ROUTED M1 ( 100 200 ) ( 900 200 ) ;
    END NETS
    END DESIGN
    """
}
