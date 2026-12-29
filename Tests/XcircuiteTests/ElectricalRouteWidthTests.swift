import CircuiteFoundation
import DesignFlowKernel
import ElectricalSignoffCore
import ElectricalSignoffEngine
import Foundation
import LayoutCore
import LayoutIO
import LayoutIR
import LayoutTech
import LEF
import LayoutVerify
import LogicIR
import LogicDesignSerialization
import MaskGeometry
import PDKCore
import PEXCore
import PhysicalDesignCore
import PhysicalDesignEngine
import Testing
import ToolQualification
@testable import Xcircuite

@Suite("Exact electrical route width")
struct ElectricalRouteWidthTests {
    @Test("path and rectangle projection retain complete square-cap geometry", .timeLimit(.minutes(1)), arguments: [false, true])
    func retainsActualGeometry(rectangle: Bool) throws {
        let geometry: LayoutGeometry = rectangle
            ? .rect(.init(origin: .zero, size: .init(width: 12, height: 2)))
            : .path(.init(points: [.init(x: 1, y: 1), .init(x: 11, y: 1)], width: 2, endCap: .extend))
        let snapshot = try projected(geometry)
        let segment = try #require(snapshot.routes.first?.segments.first)
        #expect(segment.widthDBU == 2_000)
        #expect(segment.x1 == 1_000 && segment.y1 == 1_000 && segment.x2 == 11_000 && segment.y2 == 1_000)
        #expect(snapshot.unitsPerMicron == 1_000)
        let expected = PhysicalDesignSnapshot.Rect(x: 0, y: 0, width: 12_000, height: 2_000)
        #expect(try footprint(segment) == expected)
    }

    @Test("flat caps preserve ordered source points and exact footprint", .timeLimit(.minutes(1)),
          arguments: ["flush", "half-width", "custom", "retraction", "reversed", "vertical"])
    func retainsFlatEndpointSemantics(scenario: String) throws {
        let begin: Double = scenario == "half-width" ? 1 : scenario == "retraction" ? -0.5 : scenario == "flush" ? 0 : 0.25
        let end: Double = scenario == "half-width" ? 1 : scenario == "flush" ? 0 : 0.75
        let points: [LayoutPoint] = scenario == "vertical" ? [.init(x: 1, y: 1), .init(x: 1, y: 11)]
            : scenario == "reversed" ? [.init(x: 11, y: 1), .init(x: 1, y: 1)]
            : [.init(x: 1, y: 1), .init(x: 11, y: 1)]
        let cap: LayoutPathEndCap = scenario == "flush" ? .truncate
            : scenario == "half-width" ? .extend : .custom(begin: begin, end: end)
        let snapshot = try projected(.path(.init(points: points, width: 2, endCap: cap)))
        let segment = try #require(snapshot.routes.first?.segments.first)
        #expect(segment.x1 == Int64(points[0].x * 1_000) && segment.y1 == Int64(points[0].y * 1_000))
        #expect(segment.x2 == Int64(points[1].x * 1_000) && segment.y2 == Int64(points[1].y * 1_000))
        #expect(segment.endpointExtensions == .init(beginDBU: Int64(begin * 1_000), endDBU: Int64(end * 1_000)))
        let expected: PhysicalDesignSnapshot.Rect
        if scenario == "vertical" {
            expected = .init(x: 0, y: 750, width: 2_000, height: 11_000)
        } else if scenario == "reversed" {
            expected = .init(x: 250, y: 0, width: 11_000, height: 2_000)
        } else {
            expected = .init(x: 1_000 - Int64(begin * 1_000), y: 0,
                width: 10_000 + Int64((begin + end) * 1_000), height: 2_000)
        }
        #expect(try segment.qualifiedFootprint() == expected)
    }

    @Test("actual DEF projection preserves special net class, absent USE and explicit wire meaning", .timeLimit(.minutes(1)),
          arguments: ["ROUTED", "FIXED", "COVER"])
    func retainsDEFRouteDeclaration(status: String) throws {
        let text = """
        VERSION 5.8 ; DESIGN top ; UNITS DISTANCE MICRONS 1000 ;
        SPECIALNETS 1 ;
        - VDD + \(status) M1 200 ( 1000 1000 250 ) ( 11000 1000 750 ) ;
        END SPECIALNETS END DESIGN
        """
        let technology = LayoutTechDatabase.standard()
        let document = try MaskDataFormatConverter(tech: technology).importFromData(Data(text.utf8), format: .def)
        let snapshot = try ElectricalStandardLayoutSnapshotBuilder().build(document: document,
            technology: technology, sourceFormat: "def")
        let net = try #require(snapshot.nets.first)
        #expect(net.routingClass == .special && net.defUse == nil)
        let route = try #require(snapshot.routes.first)
        #expect(route.defStatus?.rawValue == status && route.defShape == nil)
        let segment = try #require(route.segments.first)
        #expect(segment.x1 == 1_000 && segment.x2 == 11_000 && segment.widthDBU == 200)
        #expect(segment.endpointExtensions == .init(beginDBU: 250, endDBU: 750))
        #expect(try segment.qualifiedFootprint() == .init(x: 750, y: 900, width: 11_000, height: 200))
    }

    @Test("nonrepresentable routes retain typed failures", .timeLimit(.minutes(1)),
          arguments: ["round", "polygon", "diagonal", "zero-length", "odd", "sub-grid", "nonfinite", "cap-overflow", "span-overflow"])
    func rejectsLossyRouteProfiles(scenario: String) throws {
        var path = LayoutPath(points: [.zero, .init(x: 10, y: 0)], width: 2, endCap: .extend)
        switch scenario {
        case "round": path.endCap = .round
        case "diagonal": path.points[1].y = 1
        case "zero-length": path.points[1] = .zero
        case "odd": path.width = 0.001
        case "sub-grid": path.width = 0.0015
        case "nonfinite": path.width = .infinity
        case "cap-overflow":
            path.width = 4.096
            path.points = [.init(x: Double(Int64.max - 2_047) / 1_000, y: 0),
                           .init(x: Double(Int64.max - 18_431) / 1_000, y: 0)]
        case "span-overflow":
            path.points = [.init(x: -4_700_000_000_000_000, y: 0), .init(x: 4_700_000_000_000_000, y: 0)]
        default: break
        }
        let geometry: LayoutGeometry = scenario == "polygon"
            ? .polygon(.init(points: [.zero, .init(x: 10, y: 0), .init(x: 10, y: 2), .init(x: 0, y: 2)]))
            : .path(path)
        do {
            _ = try projected(geometry)
            Issue.record("Unsupported geometry was admitted: \(scenario)")
        } catch let error as ElectricalStandardLayoutImportError {
            switch error {
            case .unsupportedRouteGeometry: #expect(!["odd", "sub-grid", "nonfinite", "cap-overflow", "span-overflow"].contains(scenario))
            case .malformedGeometry: #expect(["odd", "sub-grid", "nonfinite", "cap-overflow", "span-overflow"].contains(scenario))
            default: Issue.record("Wrong typed route failure: \(error)")
            }
        }
    }

    @Test("actual source-bound native routing survives DEF preparation with exact footprints and contacts", .timeLimit(.minutes(1)), arguments: ["direct", "via", "ambiguous"])
    func nativeSourceRouteSurvivesStandardPreparation(accessMode: String) async throws {
        let ambiguous = accessMode == "ambiguous"
        let requiresVia = accessMode == "via"
        let cellsLEF = Self.nativeCells(ambiguous: ambiguous)
        let fixture = try await nativeRoute(cellsLEF: cellsLEF, ambiguous: ambiguous, horizontalTracks: requiresVia ? 16 : 50)
        let result = try await PhysicalDesignEngine(artifactStore: fixture.store).execute(fixture.request)
        #expect(result.status == .completed, "\(result.diagnostics)")
        let nativeBinding = try #require(result.payload.physicalDesign?.layoutArtifact)
        let canonical = try PhysicalDesignJSONCodec().decode(PhysicalDesignSnapshot.self, from: await fixture.store.read(nativeBinding))
        let defBinding = try #require(result.artifactBindings.first { $0.descriptor.format == .def })
        let defBytes = try await fixture.store.read(defBinding)
        Attachment.record(Array(defBytes), named: "native-route-input.def")
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "native-route-host-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { do { try FileManager.default.removeItem(at: root) } catch { Issue.record("Fixture cleanup failed: \(error)") } }
        try defBytes.write(to: root.appending(path: "route.def"))
        try await fixture.store.read(nativeBinding).write(to: root.appending(path: "native-original.json"))
        let retainedDEF = try FlowArtifactBinding(logicalID: "native-routed-def", reference: defBinding.reference,
            availability: .local(artifactID: defBinding.reference.id, rootID: XcircuiteWorkspaceStore.workspaceArtifactRootID,
                relativePath: try .init(segments: ["route.def"])))
        let retainedOriginal = try ElectricalArtifactBinding(logicalID: "native-original-route", reference: nativeBinding.reference,
            availability: .local(artifactID: nativeBinding.reference.id, rootID: XcircuiteWorkspaceStore.workspaceArtifactRootID,
                relativePath: try .init(segments: ["native-original.json"])))
        try Data(Self.nativeTechnology.utf8).write(to: root.appending(path: "technology.lef"))
        try Data(cellsLEF.utf8).write(to: root.appending(path: "cells.lef"))
        let mapping = ElectricalStandardLayoutLayerMapping(layers: ["metH": .init(gdsLayer: 2), "metV": .init(gdsLayer: 3), "cutHV": .init(gdsLayer: 4)])
        try JSONEncoder().encode(mapping).write(to: root.appending(path: "mapping.json"))
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let executor = try XcircuiteFlowStageExecutorSpec.electricalStandardLayoutImport(.init(
            layoutInput: .artifact(retainedDEF), layoutFormat: .def,
            technologyInput: .path("technology.lef"), technologyLayerMappingInput: .path("mapping.json"),
            standardCellLibraryInput: .path("cells.lef"), topCellName: "top"
        )).makeExecutor(projectRoot: root)
        let identity = try await store.loadManifest().identity
        let runtime = try XcircuiteFlowRuntime(toolRegistry: ToolRegistry(), healthResults: [:], executors: [executor], workspaceStore: store)
        let importFlow = try await runtime.run(request: .init(workspaceID: try .init(rawValue: identity.projectID),
            runID: "native-route-import", intent: "Prepare source-bound native DEF with retained cell LEF",
            stages: [.init(stageID: executor.stageID, displayName: "Import")]))
        let prepared = try #require(importFlow.stages.first)
        if ambiguous {
            #expect(prepared.status == .blocked)
            #expect(prepared.diagnostics.contains {
                $0.code == "ELECTRICAL_SOURCE_PIN_ACCESS_UNAVAILABLE"
                    && $0.message.contains("expected one source terminal for U2:A, found 3")
            })
            #expect(!prepared.artifacts.contains { $0.logicalID == "electrical-standard-physical-snapshot" })
            return
        }
        #expect(prepared.status == .succeeded, "\(prepared.diagnostics)")
        let binding = try #require(prepared.artifacts.first { $0.logicalID == "electrical-standard-physical-snapshot" })
        #expect((await store.verifyArtifact(binding)).isVerified)
        let reconstructed = try PhysicalDesignJSONCodec().decode(PhysicalDesignSnapshot.self, from: await store.read(from: binding.path))
        #expect(reconstructed.unitsPerMicron == canonical.unitsPerMicron)
        #expect(reconstructed.cells.map { "\($0.id):\($0.master):\($0.x):\($0.y):\($0.width):\($0.height):\($0.orientation)" }
            == canonical.cells.map { "\($0.id):\($0.master):\($0.x):\($0.y):\($0.width):\($0.height):\($0.orientation)" })
        #expect(reconstructed.pins.count == 2)
        let driver = try #require(reconstructed.pins.first { $0.cellID == "U1" && $0.name == "Y" })
        let load = try #require(reconstructed.pins.first { $0.cellID == "U2" && $0.name == "A" })
        #expect(driver.direction == "output" && load.direction == "input")
        #expect(driver.netID == "N" && load.netID == "N" && driver.accessLayer == 2 && load.accessLayer == 2)
        #expect(driver.x == 2250 && driver.y == 1300 && load.x == 6500 && load.y == 3300)
        let accessBytes = Data(try #require(reconstructed.metadata["sourcePinAccess"]).utf8)
        let access = try #require(JSONSerialization.jsonObject(with: accessBytes) as? [[String: Any]])
        let loadAccess = try #require(access.first { ($0["cellID"] as? String) == "U2" })
        #expect(loadAccess["master"] as? String == "INV_X1" && loadAccess["pin"] as? String == "A")
        #expect(loadAccess["portLayer"] as? Int == 2)
        let viaIDs = try #require(loadAccess["contactedViaIDs"] as? [String])
        if requiresVia {
            #expect(loadAccess["wireLayer"] as? Int == 3)
            #expect(loadAccess["contactedViaMasters"] as? [String] == ["hv"])
            #expect(viaIDs.count == 1)
            #expect(canonical.vias.contains { $0.x == load.x && $0.y == load.y && $0.master == "hv" })
        } else {
            #expect(loadAccess["wireLayer"] as? Int == 2)
            #expect(loadAccess["contactedViaMasters"] as? [String] == [])
            #expect(viaIDs.isEmpty)
        }

        #expect(!canonical.vias.isEmpty && !canonical.routes.isEmpty)
        func signatures(_ snapshot: PhysicalDesignSnapshot) throws -> Set<String> {
            try Set(snapshot.routes.flatMap { route in
                try route.segments.map { segment in
                    let rect = try footprint(segment)
                    return "\(route.netID):\(segment.layer):\(segment.widthDBU ?? -1):\(rect.x):\(rect.y):\(rect.width):\(rect.height)"
                }
            })
        }
        #expect(try signatures(reconstructed) == signatures(canonical))
        func contacts(_ snapshot: PhysicalDesignSnapshot) -> Set<String> {
            Set(snapshot.vias.map { "\($0.netID):\($0.master ?? "unknown"):\($0.x):\($0.y):\($0.lowerLayer):\($0.upperLayer)" })
        }
        #expect(contacts(reconstructed) == contacts(canonical))
        let technology = try mapping.apply(to: TechFormatConverter().loadTech(from: root.appending(path: "technology.lef")))
        let decoded = try MaskDataFormatConverter(tech: technology, standardCellLibrary: try LEFLibraryReader.read(Data(cellsLEF.utf8))).importDocument(from: root.appending(path: "route.def"), format: .def)
        let nativeDocument = try layoutFootprints(canonical, technology: technology)
        let layers = Set(technology.layers.filter { ["metH", "metV"].contains($0.id.name) }.map(\.id))
        let extractor = LayoutConnectivityExtractor()
        let decodedCapture = try extractor.captureConductors(document: decoded, tech: technology, conductiveLayers: layers)
        let canonicalCapture = try extractor.captureConductors(document: nativeDocument, tech: technology, conductiveLayers: layers)
        let commonScale = max(decodedCapture.coordinateUnits.scale.databaseUnitsPerMicrometer,
                              canonicalCapture.coordinateUnits.scale.databaseUnitsPerMicrometer)
        let decodedRegions = try capturedRegions(decodedCapture, technology: technology, commonScale: commonScale)
        let canonicalRegions = try capturedRegions(canonicalCapture, technology: technology, commonScale: commonScale)
        #expect(Set(decodedRegions.keys) == Set(canonicalRegions.keys))
        for (layer, region) in canonicalRegions {
            #expect(try region.symmetricDifference(try #require(decodedRegions[layer])).isEmpty)
        }
        #expect(!decodedCapture.contacts.isEmpty && !canonicalCapture.contacts.isEmpty)
        #expect(try contactSignatures(decodedCapture, commonScale: commonScale)
                == contactSignatures(canonicalCapture, commonScale: commonScale))
        #expect(decodedCapture.footprints.filter(\.isCut).count == canonicalCapture.footprints.filter(\.isCut).count)
        let manifestBinding = try #require(prepared.artifacts.first { $0.logicalID == "electrical-standard-layout-input-manifest" })
        let manifest = try JSONDecoder().decode(ElectricalSignoffInputArtifactManifest.self, from: await store.read(from: manifestBinding.path))
        #expect(manifest.inputArtifacts.count == 4)
        for original in manifest.inputArtifacts { #expect((await store.verifyArtifact(original)).isVerified) }
        #expect(manifest.inputArtifacts.first { $0.logicalID == "electrical-standard-layout-input" }?.reference == defBinding.reference)
        #expect(manifest.inputArtifacts.first { $0.logicalID == "electrical-standard-cell-library-input" }?.reference
            == fixture.request.processAssets["cells"]?.reference)
        let capturedIdentities = try JSONDecoder().decode([ArtifactReference].self,
            from: Data(try #require(reconstructed.metadata["sourcePinAccessInputIdentities"]).utf8))
        #expect(Set(capturedIdentities) == Set(manifest.inputArtifacts.map(\.reference)))

        let importLedger = try await store.loadRunLedger(runID: "native-route-import")
        #expect(importLedger.stages.first?.artifacts == prepared.artifacts)
        var request = try await nativeElectricalRequest(physical: binding, snapshot: reconstructed,
            sourceRequest: fixture.request, sourceStore: fixture.store, root: root, store: store)
        request.inputBindings.append(retainedOriginal)
        for source in manifest.inputArtifacts + [manifestBinding] {
            request.inputBindings.append(try .init(logicalID: source.logicalID, reference: source.reference, availability: source.availability))
        }

        let topology = try await ElectricalTopologyExtractionService(sourceLoader: LocalElectricalTopologySourceLoader(
            artifactReader: FileSystemElectricalArtifactReader(rootURL: root, rootID: XcircuiteWorkspaceStore.workspaceArtifactRootID))).extract(request: request)
        #expect(topology.loads.count == 1 && topology.loads.first?.nodeID == "pin:U2:A:\(load.id)")
        #expect(!topology.nodes.contains { $0.id.hasPrefix("gate-pin:") })
        #expect(topology.devices.count == 2 && topology.vias.count == canonical.vias.count)
        #expect(topology.segments.count == canonical.routes.flatMap(\.segments).count)
        #expect(topology.segments.allSatisfy { $0.widthMicron == 0.1 && $0.thicknessMicron == 0.2 })
        let totalR = topology.segments.reduce(0) { $0 + $1.resistanceOhm }
        let sumBudget = Double(topology.segments.count) * Double.ulpOfOne * 0.141
        #expect(abs(totalR - 0.141) <= sumBudget)
        let topologyBinding = try await writeElectrical(JSONEncoder().encode(topology), name: "native-topology", kind: .other, root: root, store: store)
        request.topologyArtifact = topologyBinding.reference
        request.inputBindings.append(topologyBinding)
        try JSONEncoder().encode(request).write(to: root.appending(path: "native-electrical-request.json"))
        let signoff = try XcircuiteFlowStageExecutorSpec.electricalSignoff(.init(stageID: "electrical",
            requestPath: "native-electrical-request.json", axes: [.powerIntegrity])).makeExecutor(projectRoot: root)
        let signoffRuntime = try XcircuiteFlowRuntime(toolRegistry: ToolRegistry(), healthResults: [:], executors: [signoff], workspaceStore: store)
        let signoffFlow = try await signoffRuntime.run(request: .init(workspaceID: try .init(rawValue: identity.projectID),
            runID: request.runID, intent: "Verify actual routed source widths with explicit synthetic sheet characterization",
            stages: [.init(stageID: "electrical", displayName: "Electrical")]))
        let signoffStage = try #require(signoffFlow.stages.first)
        let retainedBinding = try #require(signoffStage.artifacts.first { $0.logicalID == "electrical-signoff-run-result" })
        let retained = try JSONDecoder().decode(ElectricalSignoffRunResult.self, from: await store.loadArtifactContent(for: retainedBinding))
        let axis = try #require(retained.axisResults[.powerIntegrity])
        #expect(axis.status == .completed && retained.status == .completed, "\(axis.diagnostics)")
        let values = Dictionary(uniqueKeysWithValues: axis.payload.metrics.map { ($0.name, $0.value) })
        // A chain Laplacian's condition grows quadratically with node count;
        // Gauss-Jordan operation count bounds rounding by O(n^3) epsilon.
        let n = Double(topology.nodes.count)
        let voltageBudget = n * n * n * Double.ulpOfOne * 1.8
        let minimumR = try #require(topology.segments.map(\.resistanceOhm).min())
        let densityBudget = voltageBudget / minimumR / (0.1 * 0.2)
        #expect(abs(try #require(values["static-ir-drop"]) - 0.00141) <= voltageBudget)
        #expect(abs(try #require(values["dynamic-ir-drop"]) - 0.00423) <= voltageBudget)
        #expect(abs(try #require(values["segment-current-density"]) - 1.5) <= densityBudget)
        #expect(Set(axis.payload.findings.map(\.code)) == ["electrical.ir.dynamic-drop", "electrical.em.segment-density"])
        #expect(signoffStage.gates.first { $0.gateID == "artifact-integrity" }?.status == .passed)
        #expect(signoffStage.gates.first { $0.gateID == "ir-drop" }?.status == .failed)
        #expect(signoffStage.gates.first { $0.gateID == "electromigration" }?.status == .failed)
        #expect(axis.provenance.inputs == request.executionInputArtifacts)
        #expect((try await store.loadRunLedger(runID: request.runID)).stages.first?.artifacts == signoffStage.artifacts)
        for reference in signoffStage.artifacts { #expect((await store.verifyArtifact(reference)).isVerified) }
        Attachment.record(Array(try JSONEncoder().encode(topology)), named: "native-def-topology.json")
        Attachment.record(Array(try JSONEncoder().encode(retained)), named: "native-def-electrical-result.json")
        #expect(result.payload.claims.geometry == .verified && result.payload.claims.production == .blocked)
        Attachment.record(Array(defBytes), named: "native-route.def")
        Attachment.record(Array(try PhysicalDesignJSONCodec().encode(canonical)), named: "native-route-canonical.json")
        Attachment.record(Array(try PhysicalDesignJSONCodec().encode(reconstructed)), named: "native-route-reconstructed.json")
    }

    @Test("host retained native electrical results follow actual width and preserve ledger inputs", .timeLimit(.minutes(1)), arguments: [Int64(1_000), 2_000])
    func widthChangesNativeElectricalResults(widthDBU: Int64) async throws {
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "electrical-host-width-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { do { try FileManager.default.removeItem(at: root) } catch { Issue.record("Fixture cleanup failed: \(error)") } }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "width-\(widthDBU)"
        var request = try await electricalRequest(widthDBU: widthDBU, root: root, store: store, runID: runID)
        let topology = try await ElectricalTopologyExtractionService(sourceLoader: LocalElectricalTopologySourceLoader(artifactReader: FileSystemElectricalArtifactReader(rootURL: root, rootID: XcircuiteWorkspaceStore.workspaceArtifactRootID))).extract(request: request)
        let segment = try #require(topology.segments.first)
        let width = Double(widthDBU) / 1_000
        let expectedR = 0.002 * 10 / width
        #expect(segment.widthMicron == width && segment.resistanceOhm == expectedR)
        #expect(segment.thicknessMicron == 0.2)
        #expect(topology.loads.count == 1 && topology.loads.first?.nodeID == segment.fromNodeID)
        let topologyBinding = try await writeElectrical(JSONEncoder().encode(topology), name: "topology", kind: .other, root: root, store: store)
        request.topologyArtifact = topologyBinding.reference
        request.inputBindings.append(topologyBinding)
        try JSONEncoder().encode(request).write(to: root.appending(path: "electrical-request.json"))
        let executor = try XcircuiteFlowStageExecutorSpec.electricalSignoff(.init(
            stageID: "electrical", requestPath: "electrical-request.json", axes: [.powerIntegrity]
        )).makeExecutor(projectRoot: root)
        let runtime = try XcircuiteFlowRuntime(toolRegistry: ToolRegistry(), healthResults: [:], executors: [executor], workspaceStore: store)
        let identity = try await store.loadManifest().identity
        let flow = try await runtime.run(request: .init(workspaceID: try .init(rawValue: identity.projectID), runID: runID,
            intent: "Verify synthetic width-dependent electrical observations", stages: [.init(stageID: "electrical", displayName: "Electrical")]))
        let stage = try #require(flow.stages.first)
        let resultBinding = try #require(stage.artifacts.first { $0.logicalID == "electrical-signoff-run-result" })
        let retained = try JSONDecoder().decode(ElectricalSignoffRunResult.self, from: await store.read(from: resultBinding.path))
        let axis = try #require(retained.axisResults[.powerIntegrity])
        Attachment.record(Array(try JSONEncoder().encode(retained)), named: "host-width-\(widthDBU)-result.json")
        Attachment.record(Array(try JSONEncoder().encode(topology)), named: "host-width-\(widthDBU)-topology.json")
        #expect(axis.status == .completed && retained.status == .completed, "\(axis.diagnostics)")
        let values = Dictionary(uniqueKeysWithValues: axis.payload.metrics.map { ($0.name, $0.value) })
        let voltageBudget = 16 * Double.ulpOfOne * 1.8
        let densityBudget = voltageBudget / expectedR / (width * 0.2)
        #expect(abs(try #require(values["static-ir-drop"]) - 0.01 * expectedR) <= voltageBudget)
        #expect(abs(try #require(values["dynamic-ir-drop"]) - 0.03 * expectedR) <= voltageBudget)
        #expect(abs(try #require(values["segment-current-density"]) - 0.03 / (width * 0.2)) <= densityBudget)
        #expect(Set(axis.payload.findings.map(\.code)) == (widthDBU == 1_000 ? ["electrical.ir.dynamic-drop", "electrical.em.segment-density"] : []))
        let expectedGate: FlowGateStatus = widthDBU == 1_000 ? .failed : .passed
        #expect(stage.gates.first { $0.gateID == "electromigration" }?.status == expectedGate)
        #expect(stage.gates.first { $0.gateID == "ir-drop" }?.status == expectedGate)
        #expect(stage.gates.first { $0.gateID == "artifact-integrity" }?.status == .passed)
        #expect(axis.provenance.inputs == request.executionInputArtifacts)
        let retainedRequestBinding = try #require(stage.artifacts.first { $0.logicalID == "electrical-signoff-request" })
        let retainedRequest = try JSONDecoder().decode(ElectricalSignoffRequest.self, from: await store.read(from: retainedRequestBinding.path))
        #expect(retainedRequest.inputBindings == request.inputBindings)
        let ledger = try await store.loadRunLedger(runID: runID)
        #expect(ledger.stages.first?.artifacts == stage.artifacts)
        for binding in stage.artifacts { #expect((await store.verifyArtifact(binding)).isVerified) }
    }

    @Test("bound host unknown width remains unavailable without topology artifacts", .timeLimit(.minutes(1)))
    func hostUnknownWidthRemainsUnavailable() async throws {
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "electrical-host-unknown-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { do { try FileManager.default.removeItem(at: root) } catch { Issue.record("Fixture cleanup failed: \(error)") } }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let request = try await electricalRequest(widthDBU: nil, root: root, store: store, runID: "unknown-width")
        let source = try await LocalElectricalTopologySourceLoader(artifactReader: FileSystemElectricalArtifactReader(rootURL: root, rootID: XcircuiteWorkspaceStore.workspaceArtifactRootID)).load(request: request)
        let segment = try #require(source.physicalDesign.routes.first?.segments.first)
        #expect(segment.widthDBU == nil)
        await #expect(throws: ElectricalSignoffError.insufficientTopology("route segment \(segment.id) has unqualified width")) {
            try await ElectricalTopologyExtractionService(sourceLoader: LocalElectricalTopologySourceLoader(artifactReader: FileSystemElectricalArtifactReader(rootURL: root, rootID: XcircuiteWorkspaceStore.workspaceArtifactRootID))).extract(request: request)
        }
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: "topology.json").path))
        #expect(request.topologyArtifact == nil)
    }

    func writeElectrical(_ data: Data, name: String, kind: ArtifactKind, root: URL, store: XcircuiteWorkspaceStore) async throws -> ElectricalArtifactBinding {
        try data.write(to: root.appending(path: "\(name).json"))
        let binding = try await store.makeArtifactBinding(forProjectRelativePath: "\(name).json", logicalID: name, role: .input, kind: kind, format: .json)
        if name == "physical" { Attachment.record(Array(data), named: "host-physical-input.json") }
        return try .init(logicalID: binding.logicalID, reference: binding.reference, availability: binding.availability)
    }

    /// Writes one synthetic sheet-law project into `root` and returns the request that binds it.
    func electricalRequest(widthDBU: Int64?, root: URL, store: XcircuiteWorkspaceStore, runID: String) async throws -> ElectricalSignoffRequest {
        let layer = LayoutLayerID(name: "M1", purpose: "drawing"), net = LayoutNet(name: "VDD")
        // The synthetic source explicitly declares material and current. It is
        // a uniform-sheet law fixture, not foundry or production qualification.
        let route = LayoutShape(layer: layer, netID: net.id, geometry: .path(.init(points: [.zero, .init(x: 10, y: 0)],
            width: Double(widthDBU ?? 1_000) / 1_000, endCap: .extend)))
        let cell = LayoutCell(name: "top", shapes: [route], pins: [.init(name: "VDD", position: .zero, size: .init(width: 0.1, height: 0.1), layer: layer, netID: net.id, direction: .input)], nets: [net])
        var physical = try ElectricalStandardLayoutSnapshotBuilder().build(document: .init(name: "sheet", cells: [cell], topCellID: cell.id), technology: .standard(), sourceFormat: "synthetic-developer-geometry")
        // The canonical fixture explicitly owns its synthetic load pin. Geometry
        // projection supplies the route dimensions; it does not infer cell ownership.
        physical.cells = [.init(id: "load", master: "SYNTHETIC_LOAD", x: 0, y: 0, width: 100, height: 100, placed: true)]
        physical.pins[0].cellID = "load"
        if widthDBU == nil { physical.routes[0].segments[0].widthDBU = nil }
        let gate = GateDesign(topModuleName: "top", modules: [.init(id: "top", name: "top", ports: [],
            cells: [.init(id: "load", type: "SYNTHETIC_LOAD", instanceName: "load", pins: [.init(id: "load-vdd", name: "VDD", direction: .input, netID: "VDD")])],
            nets: [.init(id: "VDD", name: "VDD")])])
        let design = try LogicDesignSnapshotCodec.finalized(.init(rtl: .init(topModuleName: "top"), gate: gate))
        let pdk = PDKManifest(processID: "synthetic-sheet", version: "1", corners: [.init(cornerID: "typical", pvt: .init(process: .init(name: "typical", nominal: true), voltage: 1.8, temperatureCelsius: 25))])
        let physicalBinding = try await writeElectrical(PhysicalDesignJSONCodec().encode(physical), name: "physical", kind: .layout, root: root, store: store)
        let designBinding = try await writeElectrical(LogicDesignSnapshotCodec.encode(design), name: "design", kind: .netlist, root: root, store: store)
        let pdkBinding = try await writeElectrical(PDKManifestCodec.encode(pdk), name: "pdk", kind: .technology, root: root, store: store)
        let segment = physical.routes[0].segments[0]
        let rules = ElectricalTopology.RuleSet(maximumIRDropV: 0.00045, maximumCurrentDensityAperSquareMicron: 0.1,
            maximumViaCurrentDensityAperSquareMicron: 1, minimumESDResistanceOhm: 1)
        let profile = ElectricalTopologyExtractionProfile(netRules: [.init(netID: "VDD", kind: .power, nominalVoltageV: 1.8, domainID: "core")],
            sourceRules: [.init(id: "source", netID: "VDD", nodeID: "route:\(physical.routes[0].id):\(segment.id):to", voltageV: 1.8, maxCurrentA: 0.1)],
            loadRules: [.init(id: "load", deviceType: "SYNTHETIC_LOAD", netID: "VDD", staticCurrentA: 0.01, dynamicCurrentA: 0.02)],
            layerRules: [.init(layer: segment.layer, thicknessMicron: 0.2, sheetResistanceOhmsPerSquare: 0.002)],
            deviceRules: [.init(master: "SYNTHETIC_LOAD", model: "SYNTHETIC_MODEL", domainID: "core", maxTerminalVoltageV: 1.8)],
            domains: [.init(id: "core", nominalVoltageV: 1.8, maximumVoltageV: 1.98, minimumVoltageV: 1.62)], rules: rules)
        let profileBinding = try await writeElectrical(JSONEncoder().encode(profile), name: "profile", kind: .other, root: root, store: store)
        let process = ElectricalProcessRuleSet(pdkDigest: pdkBinding.reference.digest.hexadecimalValue, processID: pdk.processID, pdkVersion: pdk.version,
            cornerRules: [.init(cornerID: "typical", rules: rules)])
        let processBinding = try await writeElectrical(JSONEncoder().encode(process), name: "process-rules", kind: .technology, root: root, store: store)
        let parasitics = ParasiticIR(version: ParasiticIR.currentVersion, cornerID: "typical", units: .canonical, nets: [], elements: [], metadata: [:])
        let parasiticBinding = try await writeElectrical(JSONEncoder().encode(parasitics), name: "parasitics", kind: .parasitics, root: root, store: store)
        return .init(runID: runID, inputBindings: [designBinding, physicalBinding, pdkBinding, profileBinding, processBinding, parasiticBinding],
            design: .init(artifact: designBinding.reference, topDesignName: "top", designDigest: try #require(design.designDigest)),
            physicalDesign: .init(layoutArtifact: try .init(logicalID: physicalBinding.logicalID, reference: physicalBinding.reference, availability: physicalBinding.availability),
                                  topCell: "top", layoutDigest: physicalBinding.reference.digest.hexadecimalValue),
            pdk: try .init(manifest: pdkBinding.reference, manifestLocator: .init(location: try .init(workspaceRelativePath: pdkBinding.sourcePath), role: .input, kind: .technology, format: .json),
                       processID: pdk.processID, version: pdk.version),
            parasitics: parasiticBinding.reference, topologyProfileArtifact: profileBinding.reference, processRuleArtifact: processBinding.reference,
            configuration: .init(requiredAxes: [.powerIntegrity]))
    }

    private func nativeLogicalDesign() throws -> LogicDesignSnapshot {
        let gate = GateDesign(topModuleName: "top", modules: [.init(id: "top", name: "top", ports: [],
            cells: [
                .init(id: "U1", type: "INV_X1", instanceName: "U1", pins: [.init(id: "U1/Y", name: "Y", direction: .output, netID: "N")]),
                .init(id: "U2", type: "INV_X1", instanceName: "U2", pins: [.init(id: "U2/A", name: "A", direction: .input, netID: "N")])
            ], nets: [.init(id: "N", name: "N")])])
        return try LogicDesignSnapshotCodec.finalized(.init(rtl: .init(topModuleName: "top"), gate: gate))
    }

    private func nativeElectricalRequest(physical: FlowArtifactBinding, snapshot: PhysicalDesignSnapshot,
        sourceRequest: PhysicalDesignRequest, sourceStore: InMemoryPhysicalDesignArtifactStore,
        root: URL, store: XcircuiteWorkspaceStore) async throws -> ElectricalSignoffRequest {
        let sourceDesign = try #require(sourceRequest.inputBindings.first { $0.reference == sourceRequest.design.artifact })
        let designBytes = try await sourceStore.read(sourceDesign)
        let design = try LogicDesignSnapshotCodec.decode(designBytes)
        let sourcePDK = try #require(sourceRequest.inputBindings.first { $0.reference == sourceRequest.pdk.manifest })
        let pdkBytes = try await sourceStore.read(sourcePDK)
        let pdk = try PDKManifestCodec.decode(data: pdkBytes)
        let designBinding = try await writeElectrical(designBytes, name: "native-design", kind: .netlist, root: root, store: store)
        let pdkBinding = try await writeElectrical(pdkBytes, name: "native-pdk", kind: .technology, root: root, store: store)
        #expect(designBinding.reference == sourceDesign.reference && pdkBinding.reference == sourcePDK.reference)
        let physicalBinding = try ElectricalArtifactBinding(logicalID: physical.logicalID,
            reference: physical.reference, availability: physical.availability)
        let driver = try #require(snapshot.pins.first { $0.cellID == "U1" && $0.name == "Y" })
        // Explicit synthetic material/current characterization is captured as an
        // input. Geometry and terminal binding are exclusively source-derived.
        let rules = ElectricalTopology.RuleSet(maximumIRDropV: 0.003, maximumCurrentDensityAperSquareMicron: 1,
            maximumViaCurrentDensityAperSquareMicron: 100, minimumESDResistanceOhm: 1)
        let profile = ElectricalTopologyExtractionProfile(netRules: [.init(netID: "N", kind: .power, nominalVoltageV: 1.8, domainID: "core")],
            sourceRules: [.init(id: "U1-source", netID: "N", nodeID: "pin:U1:Y:\(driver.id)", voltageV: 1.8, maxCurrentA: 0.1)],
            loadRules: [.init(id: "U2-load", deviceType: "INV_X1", netID: "N", staticCurrentA: 0.01, dynamicCurrentA: 0.02)],
            layerRules: [2, 3].map { .init(layer: $0, thicknessMicron: 0.2, sheetResistanceOhmsPerSquare: 0.002) },
            deviceRules: [.init(master: "INV_X1", model: "EXPLICIT_SHEET_FIXTURE", domainID: "core", maxTerminalVoltageV: 1.8)],
            domains: [.init(id: "core", nominalVoltageV: 1.8, maximumVoltageV: 1.98, minimumVoltageV: 1.62)], rules: rules)
        let profileBytes = try JSONEncoder().encode(profile)
        Attachment.record(Array(profileBytes), named: "native-def-profile.json")
        let profileBinding = try await writeElectrical(profileBytes, name: "native-profile", kind: .other, root: root, store: store)
        let process = ElectricalProcessRuleSet(pdkDigest: pdkBinding.reference.digest.hexadecimalValue,
            processID: pdk.processID, pdkVersion: pdk.version, cornerRules: [.init(cornerID: "typical", rules: rules)])
        let processBinding = try await writeElectrical(JSONEncoder().encode(process), name: "native-process", kind: .technology, root: root, store: store)
        let parasitics = ParasiticIR(version: ParasiticIR.currentVersion, cornerID: "typical", units: .canonical, nets: [], elements: [], metadata: [:])
        let parasiticBinding = try await writeElectrical(JSONEncoder().encode(parasitics), name: "native-parasitics", kind: .parasitics, root: root, store: store)
        return .init(runID: "native-def-signoff", inputBindings: [designBinding, physicalBinding, pdkBinding, profileBinding, processBinding, parasiticBinding],
            design: .init(artifact: designBinding.reference, topDesignName: "top", designDigest: try #require(design.designDigest)),
            physicalDesign: .init(layoutArtifact: try .init(flowBinding: physical), topCell: "top", layoutDigest: physical.reference.digest.hexadecimalValue),
            pdk: try .init(manifest: pdkBinding.reference, manifestLocator: .init(location: try .init(workspaceRelativePath: pdkBinding.sourcePath),
                role: pdkBinding.reference.descriptor.role, kind: .technology, format: .json), processID: pdk.processID,
                version: pdk.version),
            parasitics: parasiticBinding.reference, topologyProfileArtifact: profileBinding.reference,
            processRuleArtifact: processBinding.reference, configuration: .init(requiredAxes: [.powerIntegrity]))
    }

    private func layoutFootprints(_ snapshot: PhysicalDesignSnapshot, technology: LayoutTechDatabase) throws -> LayoutDocument {
        let net = LayoutNet(name: "N"), scale = Double(snapshot.unitsPerMicron)
        let shapes = try snapshot.routes.flatMap { route in
            try route.segments.map { segment in
                let rect = try footprint(segment)
                let layer = try #require(technology.layers.first { $0.gdsLayer == segment.layer })
                return LayoutShape(layer: layer.id, netID: net.id, geometry: .rect(.init(
                    origin: .init(x: Double(rect.x) / scale, y: Double(rect.y) / scale),
                    size: .init(width: Double(rect.width) / scale, height: Double(rect.height) / scale))))
            }
        }
        let vias = try snapshot.vias.map { via in
            LayoutVia(viaDefinitionID: try #require(via.master), position: .init(x: Double(via.x) / scale, y: Double(via.y) / scale), netID: net.id)
        }
        let cell = LayoutCell(name: "top", shapes: shapes, vias: vias, nets: [net])
        return .init(name: "canonical", cells: [cell], topCellID: cell.id)
    }

    private func commonCoordinate(_ value: Int32, capture: LayoutConductorSnapshot, commonScale: Double) throws -> Int32 {
        let multiplier = try #require(Int64(exactly: commonScale / capture.coordinateUnits.scale.databaseUnitsPerMicrometer))
        #expect(multiplier > 0)
        let product = Int64(value).multipliedReportingOverflow(by: multiplier)
        #expect(!product.overflow)
        return try #require(Int32(exactly: product.partialValue))
    }

    private func capturedRegions(_ capture: LayoutConductorSnapshot, technology: LayoutTechDatabase, commonScale: Double) throws -> [Int16: Region] {
        var regions: [Int16: Region] = [:]
        for item in capture.footprints where item.occurrenceIndex == 0 {
            let definition = try #require(technology.layerDefinition(for: item.layer))
            let layer = try #require(Int16(exactly: definition.gdsLayer))
            let b = item.band
            let minX = try commonCoordinate(b.minX, capture: capture, commonScale: commonScale)
            let minY = try commonCoordinate(b.minY, capture: capture, commonScale: commonScale)
            let maxX = try commonCoordinate(b.maxX, capture: capture, commonScale: commonScale)
            let maxY = try commonCoordinate(b.maxY, capture: capture, commonScale: commonScale)
            let rectangle = IRBoundary(layer: layer, datatype: 0, points: [
                .init(x: minX, y: minY), .init(x: maxX, y: minY),
                .init(x: maxX, y: maxY), .init(x: minX, y: maxY), .init(x: minX, y: minY)])
            let region = Region(layer: layer, polygons: [rectangle])
            regions[layer] = try (regions[layer] ?? Region(layer: layer)).union(region)
        }
        return regions
    }

    private func contactSignatures(_ capture: LayoutConductorSnapshot, commonScale: Double) throws -> Set<String> {
        func signature(_ index: Int) throws -> String {
            let footprint = capture.footprints[index], band = footprint.band
            return "\(footprint.layer.name):\(footprint.layer.purpose):\(footprint.isCut):\(try commonCoordinate(band.minX, capture: capture, commonScale: commonScale)):\(try commonCoordinate(band.minY, capture: capture, commonScale: commonScale)):\(try commonCoordinate(band.maxX, capture: capture, commonScale: commonScale)):\(try commonCoordinate(band.maxY, capture: capture, commonScale: commonScale))"
        }
        return try Set(capture.contacts.filter { capture.footprints[$0.firstFootprint].occurrenceIndex == 0 && capture.footprints[$0.secondFootprint].occurrenceIndex == 0 }.map { contact in
            [try signature(contact.firstFootprint), try signature(contact.secondFootprint)].sorted().joined(separator: "|")
        })
    }

    private func makeContext(store: XcircuiteWorkspaceStore, runID: String) async throws -> FlowExecutionContext {
        try await store.createWorkspace()
        _ = try await prepareTestRun(runID: runID, store: store)
        let manifest = try await store.loadManifest()
        return .init(workspaceID: try .init(rawValue: manifest.identity.projectID), runID: runID,
                     infrastructure: store, toolRegistry: ToolRegistry(), healthResults: [:])
    }

    private func nativeRoute(cellsLEF: String, ambiguous: Bool, horizontalTracks: Int64) async throws -> (request: PhysicalDesignRequest, store: InMemoryPhysicalDesignArtifactStore) {
        let store = InMemoryPhysicalDesignArtifactStore()
        let tech = try await store.registerInput(Data(Self.nativeTechnology.utf8), relativePath: "inputs/technology.lef", kind: .technology, format: .lef)
        let cells = try await store.registerInput(Data(cellsLEF.utf8), relativePath: "inputs/cells.lef", kind: .technology, format: .lef)
        let layers: [PDKLayerDefinition] = [.init(layerID: "H", name: "metH", number: 2, purpose: .metal, isRoutingLayer: true),
            .init(layerID: "V", name: "metV", number: 3, purpose: .metal, isRoutingLayer: true), .init(layerID: "C", name: "cutHV", number: 4, purpose: .via)]
        let manifest = PDKManifest(processID: "fixture", version: "1", assets: [
            .init(assetID: "tech", role: .technology, path: "technology.lef", kind: .technology, format: .lef, sha256: tech.reference.digest.hexadecimalValue, byteCount: Int64(Self.nativeTechnology.utf8.count)),
            .init(assetID: "cells", role: .cell, path: "cells.lef", kind: .technology, format: .lef, sha256: cells.reference.digest.hexadecimalValue, byteCount: Int64(cellsLEF.utf8.count))],
            layers: layers, corners: [.init(cornerID: "typical", pvt: .init(process: .init(name: "typical", nominal: true), voltage: 1.8, temperatureCelsius: 25))], crossViewMappings: [.init(mappingID: "tech", view: .lef, assetID: "tech", layerIDs: layers.map(\.layerID)),
            .init(mappingID: "cells", view: .lef, assetID: "cells", physicalNames: ["INV_X1"], layerIDs: layers.map(\.layerID))])
        let pdk = try await store.registerInput(PDKManifestCodec.encode(manifest), relativePath: "inputs/pdk.json", kind: .technology, format: .json)
        let logical = try nativeLogicalDesign()
        let design = try await store.registerInput(LogicDesignSnapshotCodec.encode(logical), relativePath: "inputs/design.json", kind: .netlist, format: .json)
        let constraints = try await store.registerInput(Data("# Geometry-only synthetic fixture.\n".utf8), relativePath: "inputs/design.sdc", kind: .constraint, format: .sdc)
        let snapshot = PhysicalDesignSnapshot(topCell: "top", die: .init(x: 0, y: 0, width: 10000, height: 10000), core: .init(x: 0, y: 0, width: 10000, height: 10000),
            rows: [1000, 3000].map { .init(id: "row_\($0)", originX: 0, originY: Int64($0), siteWidth: 100, height: 1000, siteCount: 100, siteName: "unit") },
            cells: [.init(id: "U1", master: "INV_X1", x: 500, y: 1000, width: 2000, height: 1000, placed: true),
                    .init(id: "U2", master: "INV_X1", x: 5000, y: 3000, width: 2000, height: 1000, placed: true, orientation: .fn)],
            pins: [.init(id: "U1/Y", cellID: "U1", name: "Y", x: 1700, y: 1100, netID: "N", direction: "output", accessLayer: 2),
                   .init(id: "U2/A", cellID: "U2", name: "A", x: ambiguous ? 6300 : 6500, y: ambiguous ? 3100 : 3300, netID: "N", direction: "input", accessLayer: 2)],
            nets: [.init(id: "N", pinIDs: ["U1/Y", "U2/A"])],
            blockages: [.init(x: 3000, y: 1100, width: 600, height: 2400)],
            implementationState: .init(tracks: [.init(id: "H", layer: 2, direction: "horizontal", origin: 100, spacing: 200, count: horizontalTracks),
                                               .init(id: "V", layer: 3, direction: "vertical", origin: 100, spacing: 400, count: 25)]))
        let configuration = PhysicalDesignConfiguration(dieWidth: 10000, dieHeight: 10000, coreMargin: 0, rowHeight: 1000, siteWidth: 100,
            preferredRoutingLayers: [2, 3], maximumRoutingLayer: 3, implementationConstraints: .init(routeWidth: 100, routeSpacing: 100))
        let request = PhysicalDesignRequest(runID: "native-source-route", inputBindings: [pdk, design, constraints],
            design: .init(artifact: design.reference, topDesignName: "top", designDigest: try #require(logical.designDigest)),
            constraints: constraints, requestedModeIDs: ["geometry"],
            pdk: try .init(manifest: pdk.reference, manifestLocator: .init(location: try .init(workspaceRelativePath: pdk.path), role: pdk.descriptor.role,
                      kind: pdk.descriptor.kind, format: pdk.descriptor.format), processID: "fixture", version: "1"),
            stage: .globalRouting, configuration: configuration, initialSnapshot: snapshot, processAssets: ["tech": tech, "cells": cells])
        return (request, store)
    }

    private static let nativeTechnology = """
    VERSION 5.8 ; UNITS DATABASE MICRONS 1000 ; END UNITS
    LAYER metH TYPE ROUTING ; DIRECTION HORIZONTAL ; PITCH 0.2 ; OFFSET 0.1 ; WIDTH 0.1 ; SPACING 0.1 ; END metH
    LAYER cutHV TYPE CUT ; WIDTH 0.05 ; SPACING 0.05 ; END cutHV
    LAYER metV TYPE ROUTING ; DIRECTION VERTICAL ; PITCH 0.4 ; OFFSET 0.1 ; WIDTH 0.1 ; SPACING 0.1 ; END metV
    SITE unit CLASS CORE ; SIZE 0.1 BY 1 ; SYMMETRY X Y R90 ; END unit
    VIA hv DEFAULT
      LAYER metH ; RECT -0.1 -0.1 0.1 0.1 ;
      LAYER cutHV ; RECT -0.025 -0.025 0.025 0.025 ;
      LAYER metV ; RECT -0.1 -0.1 0.1 0.1 ; RESISTANCE 0.75 ;
    END hv END LIBRARY
    """

    private static func nativeCells(ambiguous: Bool) -> String {
        let bounds = ambiguous ? "0.1 0.1 0.7 0.7" : "0.1 0.2 0.7 0.4"
        return """
        VERSION 5.8 ; UNITS DATABASE MICRONS 1000 ; END UNITS
        MACRO INV_X1 CLASS CORE ; SIZE 2 BY 1 ; SYMMETRY X Y R90 ; SITE unit ;
          PIN Y DIRECTION OUTPUT ; USE SIGNAL ; PORT LAYER metH ; RECT 1.2 0.1 1.8 0.7 ; END END Y
          PIN A DIRECTION INPUT ; USE SIGNAL ; PORT LAYER metH ; RECT \(bounds) ; END END A
          OBS LAYER metH ; RECT 0.9 0 1.1 0.8 ; END
        END INV_X1 END LIBRARY
        """
    }

    private func projected(_ geometry: LayoutGeometry) throws -> PhysicalDesignSnapshot {
        let net = LayoutNet(name: "VDD")
        let cell = LayoutCell(name: "top", shapes: [.init(layer: .init(name: "M1", purpose: "drawing"), netID: net.id, geometry: geometry)], nets: [net])
        return try ElectricalStandardLayoutSnapshotBuilder().build(document: .init(name: "actual", cells: [cell], topCellID: cell.id),
            technology: .standard(), sourceFormat: "developer-geometry")
    }

    private func footprint(_ segment: PhysicalDesignSnapshot.RouteSegment) throws -> PhysicalDesignSnapshot.Rect {
        try segment.qualifiedFootprint()
    }
}
