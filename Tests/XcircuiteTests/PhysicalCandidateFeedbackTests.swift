import PhysicalInverterTestSupport
import CryptoKit
import Foundation
import CircuiteFoundation
import DesignFlowKernel
import DRCEngine
import ToolQualification
import LayoutCore
import LayoutIO
import LayoutLVSExtraction
import LVSEngine
import PhysicalDesignCore
import Testing
@testable import Xcircuite

@Suite("Physical candidate feedback", .timeLimit(.minutes(1)))
struct PhysicalCandidateFeedbackTests {
    @Test("candidate-before inverter master has real matching MOS views")
    func generatedInverterBaselineMatchesActualLVS() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "physical-inverter-baseline-\(UUID().uuidString)")
        defer {
            do { try FileManager.default.removeItem(at: root) }
            catch { Issue.record("Failed to clean inverter fixture: \(error)") }
        }
        let baseline = try PhysicalInverterMasterFixture.write(to: root)
        let imported = try MaskDataFormatConverter(tech: baseline.technology)
            .importDocument(from: root.appending(path: "master.gds"), format: .gds)
        let m1 = LayoutLayerID(name: "M1", purpose: "drawing")
        let rule = try #require(baseline.technology.ruleSet(for: m1))
        let scale = imported.units.scale
        #expect(scale == baseline.document.units.scale)
        let gridDBU = try scale.databaseUnits(forMicrometers: baseline.technology.grid)
        #expect(gridDBU > 0)
        let m1Shapes = imported.cells.flatMap(\.shapes).filter { $0.layer == m1 }
        #expect(!m1Shapes.isEmpty)
        for shape in m1Shapes {
            let rectangle = try PhysicalInverterMasterFixture.exactSourceRectangle(for: shape)
            let width = min(rectangle.size.width, rectangle.size.height)
            #expect(width >= rule.minWidth - max(width.ulp, rule.minWidth.ulp) * 4)
            for value in [rectangle.minX, rectangle.minY, rectangle.maxX, rectangle.maxY] {
                let coordinate = try scale.databaseUnits(forMicrometers: value)
                let restored = scale.micrometers(forDatabaseUnits: coordinate)
                #expect(Int32(exactly: coordinate) != nil && coordinate.isMultiple(of: gridDBU))
                #expect(abs(restored - value) <= max(restored.ulp, value.ulp) * 4)
            }
        }
        let extraction = try writeStandardLVSExtractionArtifacts(to: root)
        let execution = try await LayoutGDSLVSBackend().run(LVSRequest(
            layoutGDSURL: root.appending(path: "master.gds"),
            schematicNetlistURL: root.appending(path: "master.spice"), topCell: "INV",
            technologyURL: root.appending(path: "technology.json"),
            extractionProfileURL: root.appending(path: extraction.profilePath),
            extractionDeckURL: root.appending(path: extraction.deckPath), workingDirectory: root))
        #expect(execution.result.passed, "\(execution.result.diagnostics)")
        #expect(baseline.ports.keys.sorted() == ["in", "out", "vdd", "vss"])
        #expect(baseline.document.cells.count == 1)
        for (path, expected) in baseline.contentDigests {
            let actual = SHA256.hash(data: try Data(contentsOf: root.appending(path: path)))
                .map { String(format: "%02x", $0) }.joined()
            #expect(actual == expected)
        }
        let report = try #require(execution.extractionReportURL)
        let extracted = try JSONDecoder().decode(LayoutExtractionIR.self, from: Data(contentsOf: report))
        #expect(extracted.devices.count == 2)
        #expect(extracted.ports.map(\.name).sorted() == ["in", "out", "vdd", "vss"])
    }

    @Test("generated inverter baseline passes actual native GDS DRC without waivers")
    func generatedInverterBaselinePassesActualNativeDRC() async throws {
        let retained = ProcessInfo.processInfo.environment["LSI_ELECTRICAL_FLOW_OUTPUT_ROOT"]
        let parent = retained.map { URL(filePath: $0, directoryHint: .isDirectory) }
            ?? FileManager.default.temporaryDirectory
        let root = parent.appending(path: "physical-inverter-drc-\(UUID().uuidString)")
        defer {
            if retained == nil {
                do { try FileManager.default.removeItem(at: root) }
                catch { Issue.record("Failed to clean inverter DRC fixture: \(error)") }
            }
        }
        let baseline = try PhysicalInverterMasterFixture.write(to: root)
        let request = DRCRequest(layoutURL: root.appending(path: "master.gds"), topCell: "INV",
            layoutFormat: .gds, technologyURL: root.appending(path: "technology.json"),
            workingDirectory: root, backendSelection: .init(backendID: "native-gds"),
            options: .init(requireAntennaRules: true))
        let execution = try await DefaultDRCEngine(backends: [LayoutGDSDRCBackend()]).run(request)
        #expect(execution.request.layoutURL == request.layoutURL)
        #expect(execution.request.technologyURL == request.technologyURL)
        #expect(execution.request.waiverURL == nil && execution.waiverReport == nil)
        #expect(execution.result.backendID == "native-gds")
        #expect(execution.result.success && execution.result.completed, "\(execution.result.diagnostics)")
        #expect(execution.result.passed, "\(execution.result.diagnostics)")
        #expect(!execution.result.diagnostics.contains { $0.severity == .error })
        #expect(execution.result.diagnostics.allSatisfy { !$0.isWaived })
        #expect(execution.provenance.invocation?.mode == .inProcess)
        #expect(Set(execution.provenance.inputs.map { $0.digest.hexadecimalValue })
            == Set([try #require(baseline.contentDigests["master.gds"]),
                    try #require(baseline.contentDigests["technology.json"])]))
        let reportURL = try #require(execution.reportURL)
        let stored = try JSONDecoder().decode(DRCExecutionResult.self, from: Data(contentsOf: reportURL))
        #expect(stored == execution)
        let manifestURL = try #require(execution.artifactManifestURL)
        #expect(try DRCArtifactManifestVerifier().verify(manifestURL: manifestURL).isEmpty)
        let log = try String(contentsOf: URL(filePath: execution.result.logPath), encoding: .utf8)
        #expect(log.components(separatedBy: "\n").first == "0 violation(s) on INV", "\(log)")
        for (path, expected) in baseline.contentDigests {
            let actual = SHA256.hash(data: try Data(contentsOf: root.appending(path: path)))
                .map { String(format: "%02x", $0) }.joined()
            #expect(actual == expected)
        }
    }

    @Test("public preparation consumes exact full mask or refuses invalid bindings",
          arguments: ["valid", "budget", "missing-budget", "missing", "kind", "role", "unit", "port", "tamper", "ambiguous", "unused"])
    func preparesSourceBoundFullMask(scenario: String) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "physical-fullmask-\(UUID().uuidString)")
        defer {
            do { try FileManager.default.removeItem(at: root) }
            catch { Issue.record("Failed to clean full-mask fixture: \(error)") }
        }
        let baseline = try PhysicalInverterMasterFixture.write(to: root)
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "fullmask-preparation"
        _ = try await prepareTestRun(runID: runID, store: store)
        let manifest = try await store.loadManifest()
        let context = FlowExecutionContext(workspaceID: try FlowWorkspaceID(rawValue: manifest.identity.projectID),
            runID: runID, infrastructure: store, toolRegistry: ToolRegistry(), healthResults: [:])
        try Data(primaryDEF(baseline).utf8).write(to: root.appending(path: "candidate.def"), options: .atomic)
        if scenario == "unit" {
            var wrongUnits = baseline.document
            wrongUnits.units = LayoutUnits(scale: try .init(databaseUnitsPerMicrometer: 2000))
            try MaskDataFormatConverter(tech: baseline.technology).exportDocument(wrongUnits,
                to: root.appending(path: "master.gds"), format: .gds)
        }
        if scenario == "port" {
            let r = try #require(baseline.ports["in"])
            var lines = try String(contentsOf: root.appending(path: "cells.lef"), encoding: .utf8).components(separatedBy: "\n")
            let index = try #require(lines.firstIndex { $0.hasPrefix(" RECT ") })
            func grid(_ x: Double) -> Double { (x * 1000).rounded() / 1000 }
            lines[index] = " RECT \(grid(r.minX) + 0.01) \(grid(r.minY)) \(grid(r.maxX)) \(grid(r.maxY)) ;"
            try Data(lines.joined(separator: "\n").utf8).write(to: root.appending(path: "cells.lef"))
        }
        let mask = try await store.makeArtifactBinding(forProjectRelativePath: "master.gds",
            logicalID: "immutable-master-mask", role: scenario == "role" ? .primary : .input,
            kind: scenario == "kind" ? .report : .layout, format: .gdsii)
        if scenario == "tamper" {
            var bytes = try Data(contentsOf: root.appending(path: "master.gds"))
            bytes.append(0)
            try bytes.write(to: root.appending(path: "master.gds"))
        }
        let originalSources = try Dictionary(uniqueKeysWithValues:
            ["candidate.def", "master.gds", "cells.lef", "technology-ir.json"].map {
                ($0, try Data(contentsOf: root.appending(path: $0)))
            })
        let spec = XcircuiteFlowStageExecutorSpec.electricalStandardLayoutImport(.init(
            layoutInput: .path("candidate.def"), layoutFormat: scenario == "unused" ? .gds : .def,
            technologyInput: .path("technology-ir.json"), technologyFormat: .json,
            standardCellLibraryInput: .path("cells.lef"),
            standardCellLibraryMaskInput: scenario == "missing" ? .path("missing.gds") : .artifact(mask),
            derivedGDSByteLimit: scenario == "missing-budget" ? nil : scenario == "budget" ? 0 : 1_048_576,
            connectivityInput: scenario == "ambiguous" ? .path("candidate.def") : nil,
            topCellName: "TOP"))
        let decoded = try JSONDecoder().decode(XcircuiteFlowStageExecutorSpec.self, from: JSONEncoder().encode(spec))
        #expect(decoded == spec)
        let descriptor = decoded.makeDescriptor()
        #expect(descriptor.capabilities.contains { $0.operationID == "import-standard-layout" && $0.outputFormats.contains(.gdsii) })
        #expect(descriptor.trustProfile.level == .unknown)
        let executor = try decoded.makeExecutor(projectRoot: root)
        let result = try await executor.execute(stage: .init(stageID: executor.stageID, displayName: "Full mask"), context: context)
        if scenario != "valid" {
            let failures: [String: (FlowStageStatus, String, String)] = [
                "budget": (.blocked, "ELECTRICAL_STANDARD_LAYOUT_IMPORT_BLOCKED", "publication byte limit"),
                "missing-budget": (.blocked, "ELECTRICAL_STANDARD_LAYOUT_IMPORT_BLOCKED", "derivedGDSByteLimit"),
                "missing": (.failed, "ELECTRICAL_STANDARD_LAYOUT_IMPORT_FAILED", "missing.gds"),
                "kind": (.failed, "ELECTRICAL_STANDARD_LAYOUT_IMPORT_FAILED", "must be layout, but is report"),
                "role": (.blocked, "ELECTRICAL_STANDARD_LAYOUT_IMPORT_BLOCKED", "master mask must have input or output purpose"),
                "unit": (.failed, "ELECTRICAL_STANDARD_LAYOUT_IMPORT_FAILED", "identical DBU scales"),
                "port": (.blocked, "ELECTRICAL_STANDARD_PIN_UNSUPPORTED", "Full-mask PORT requires one exact top-level source metal rectangle"),
                "tamper": (.failed, "ELECTRICAL_STANDARD_LAYOUT_IMPORT_FAILED", "artifactReferenceByteCountMismatch"),
                "ambiguous": (.blocked, "ELECTRICAL_STANDARD_LAYOUT_IMPORT_BLOCKED", "no connectivity input"),
                "unused": (.blocked, "ELECTRICAL_STANDARD_LAYOUT_IMPORT_BLOCKED", "unused standard cell LEF")
            ]
            let expected = try #require(failures[scenario])
            #expect(result.status == expected.0, "\(scenario): \(result.diagnostics)")
            #expect(result.artifacts.isEmpty)
            #expect(result.diagnostics.contains { $0.code == expected.1 && $0.message.contains(expected.2) },
                    "\(scenario): \(result.diagnostics)")
            return
        }
        #expect(result.status == .succeeded, "\(result.diagnostics)")
        #expect(result.artifacts.count == 4)
        #expect(Set(result.artifacts.map(\.logicalID)) == [
            "electrical-standard-layout-input-manifest", "electrical-standard-physical-snapshot",
            "electrical-standard-derived-gds", "electrical-standard-layout-derivation",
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
        let physical = try #require(result.artifacts.first { $0.logicalID == "electrical-standard-physical-snapshot" })
        let snapshot = try JSONDecoder().decode(PhysicalDesignSnapshot.self,
            from: await store.loadArtifactContent(for: physical))
        let placedCell = try #require(snapshot.cells.first)
        #expect(placedCell.x == 10_000 && placedCell.y == 10_000)
        #expect(placedCell.width == Int64((baseline.size.width * 1_000).rounded()))
        #expect(placedCell.height == Int64((baseline.size.height * 1_000).rounded()))
        #expect(snapshot.pins.filter { $0.cellID == nil }.map(\.name).sorted() == ["in", "out", "vdd", "vss"])
        #expect(snapshot.nets.count == 4 && snapshot.routes.count == 4)
        #expect(snapshot.nets.allSatisfy { $0.routingClass == .special && $0.defUse == nil })
        for route in snapshot.routes {
            #expect(route.defStatus == .routed && route.defShape == nil)
            let segment = try #require(route.segments.first)
            #expect(route.segments.count == 1 && segment.widthDBU == 200)
            #expect(segment.endpointExtensions == .init(beginDBU: 0, endDBU: 0))
            let source = try #require(baseline.ports[route.netID])
            #expect(segment.x1 == Int64((source.center.x * 1000).rounded()) + 10000)
            #expect(segment.y1 == Int64((source.center.y * 1000).rounded()) + 10000)
            #expect(segment.x2 == (route.netID == "out" ? 30000 : 0) && segment.y2 == segment.y1)
            _ = try segment.qualifiedFootprint()
        }
        let derived = try #require(result.artifacts.first { $0.logicalID == "electrical-standard-derived-gds" })
        let lineageBinding = try #require(result.artifacts.first { $0.logicalID == "electrical-standard-layout-derivation" })
        let lineage = try JSONDecoder().decode(ElectricalStandardLayoutDerivation.self,
            from: await store.loadArtifactContent(for: lineageBinding))
        try lineage.validate()
        #expect(lineage.runID == context.runID && lineage.stageID == executor.stageID)
        #expect(lineage.output == derived)
        #expect(lineage.publicationByteLimit == 1_048_576)
        let inputManifestBinding = try #require(result.artifacts.first {
            $0.logicalID == "electrical-standard-layout-input-manifest"
        })
        let inputManifest = try JSONDecoder().decode(ElectricalSignoffInputArtifactManifest.self,
            from: await store.verifiedData(for: inputManifestBinding))
        try inputManifest.validate()
        #expect(inputManifest.runID == lineage.runID && inputManifest.stageID == lineage.stageID)
        #expect(inputManifest.inputArtifacts == lineage.inputArtifacts.sorted { $0.logicalID < $1.logicalID })
        #expect(inputManifest.inputArtifacts.count == originalSources.count)
        for input in inputManifest.inputArtifacts {
            let originalBytes = try #require(originalSources[input.path])
            #expect(try await store.verifiedData(for: input) == originalBytes)
        }
        let original = try #require(lineage.inputArtifacts.first { $0.logicalID == "electrical-standard-cell-mask-input" })
        #expect(original.reference == mask.reference && original.availability == mask.availability)
        #expect(original.producer == mask.producer)
        let derivedBytes = try await store.loadArtifactContent(for: derived)
        let composed = try MaskDataFormatConverter(tech: baseline.technology).importFromData(derivedBytes, format: .gds)
        let sourceDocument = try MaskDataFormatConverter(tech: baseline.technology).importFromData(
            await store.loadArtifactContent(for: mask), format: .gds)
        let sourceMaster = try #require(sourceDocument.cells.first { $0.name == "INV" })
        let derivedMaster = try #require(composed.cells.first { $0.name == "INV" })
        #expect(derivedMaster.shapes.map(\.geometry) == sourceMaster.shapes.map(\.geometry))
        #expect(derivedMaster.labels.map(\.text) == sourceMaster.labels.map(\.text))
        let top = try #require(composed.cells.first { $0.name == "TOP" })
        #expect(top.instances.count == 1)
        let placed = try #require(top.instances.first)
        #expect(placed.cellID == derivedMaster.id)
        #expect(placed.transform.translation == .init(x: 10, y: 10))
        #expect(placed.transform.rotationDegrees == 0 && !placed.transform.mirrorX && !placed.transform.mirrorY)
        let extraction = try writeStandardLVSExtractionArtifacts(to: root)
        try Data(".subckt TOP in out vdd vss\nXU1 in out vdd vss INV\n.ends TOP\n".utf8)
            .write(to: root.appending(path: "top.spice"))
        let masterSPICE = try Data(contentsOf: root.appending(path: "master.spice"))
        let topURL = root.appending(path: "top.spice")
        try (Data(contentsOf: topURL) + Data([10]) + masterSPICE).write(to: topURL)
        let layoutBinding = try derived.lvsArtifactBinding(for: .layout, relativeTo: root)
        #expect(layoutBinding.reference.descriptor.role == .input)
        #expect(layoutBinding.reference.id == derived.reference.id)
        #expect(layoutBinding.reference.descriptor.kind == derived.kind)
        #expect(layoutBinding.reference.descriptor.format == derived.format)
        #expect(layoutBinding.producer == writerProducer)
        #expect(layoutBinding.matchesLocalFileURL(root.appending(path: derived.path)))
        #expect(layoutBinding.verifyLocalContent())
        func lvsRequest(inputBindings: [LVSArtifactBinding] = []) -> LVSRequest {
            LVSRequest(
                layoutGDSURL: root.appending(path: derived.path), schematicNetlistURL: topURL,
                topCell: "TOP", technologyURL: root.appending(path: "technology.json"),
                extractionProfileURL: root.appending(path: extraction.profilePath),
                extractionDeckURL: root.appending(path: extraction.deckPath), workingDirectory: root,
                executionInputBindings: inputBindings)
        }
        let capturedInputs = try LVSExecutionProvenance.captureInputBindings(for: lvsRequest())
        #expect(capturedInputs.filter { $0.logicalID == "layout" }.count == 1)
        let inputs = capturedInputs.map { $0.logicalID == "layout" ? layoutBinding : $0 }
        let actual = try await LayoutGDSLVSBackend().run(lvsRequest(inputBindings: inputs))
        #expect(actual.result.passed, "\(actual.result.diagnostics)")
        #expect(actual.request.executionInputBindings.first { $0.logicalID == "layout" } == layoutBinding)
        #expect(actual.provenance.inputs.contains(layoutBinding.reference))
        for (path, bytes) in originalSources {
            #expect(try Data(contentsOf: root.appending(path: path)) == bytes)
        }
        #expect(SHA256.hash(data: try Data(contentsOf: root.appending(path: "master.gds")))
            .map { String(format: "%02x", $0) }.joined() == baseline.contentDigests["master.gds"])
    }

    private func primaryDEF(_ source: PhysicalInverterMasterFixture) -> String {
        var text = "VERSION 5.8 ;\nDESIGN TOP ;\nUNITS DISTANCE MICRONS 1000 ;\nCOMPONENTS 1 ;\n - U1 INV + PLACED ( 10000 10000 ) N ;\nEND COMPONENTS\nPINS 4 ;\n"
        for name in source.ports.keys.sorted() {
            guard let port = source.ports[name] else { continue }
            let y = Int((port.center.y * 1000).rounded()) + 10000
            let endX = name == "out" ? 30000 : 0
            let direction = name == "in" ? "INPUT" : name == "out" ? "OUTPUT" : "INOUT"
            text += " - \(name) + NET \(name) + DIRECTION \(direction) + LAYER M1 ( -100 -100 ) ( 100 100 ) + PLACED ( \(endX) \(y) ) N ;\n"
        }
        text += "END PINS\nSPECIALNETS 4 ;\n"
        for name in source.ports.keys.sorted() {
            guard let port = source.ports[name] else { continue }
            let x = Int((port.center.x * 1000).rounded()) + 10000
            let y = Int((port.center.y * 1000).rounded()) + 10000
            let endX = name == "out" ? 30000 : 0
            text += " - \(name) ( U1 \(name) ) ( PIN \(name) ) + ROUTED M1 200 ( \(x) \(y) ) ( \(endX) \(y) ) ;\n"
        }
        return text + "END SPECIALNETS\nEND DESIGN\n"
    }
}
