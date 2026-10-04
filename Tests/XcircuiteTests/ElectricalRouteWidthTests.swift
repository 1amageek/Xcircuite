import CircuiteFoundation
import DesignFlowKernel
import ElectricalSignoffCore
import ElectricalSignoffEngine
import Foundation
import LayoutCore
import LayoutIO
import LayoutTech
import LogicIR
import PDKCore
import PEXCore
import PhysicalDesignCore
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

    @Test("nonrepresentable routes retain typed failures", .timeLimit(.minutes(1)),
          arguments: ["truncate", "round", "custom", "polygon", "diagonal", "zero-length", "odd", "sub-grid", "nonfinite", "cap-overflow", "span-overflow"])
    func rejectsLossyRouteProfiles(scenario: String) throws {
        var path = LayoutPath(points: [.zero, .init(x: 10, y: 0)], width: 2, endCap: .extend)
        switch scenario {
        case "truncate": path.endCap = .truncate
        case "round": path.endCap = .round
        case "custom": path.endCap = .custom(begin: 0, end: 0)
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

    private func writeElectrical(_ data: Data, name: String, kind: ArtifactKind, root: URL, store: XcircuiteWorkspaceStore) async throws -> ElectricalArtifactBinding {
        try data.write(to: root.appending(path: "\(name).json"))
        let binding = try await store.makeArtifactBinding(forProjectRelativePath: "\(name).json", logicalID: name, role: .input, kind: kind, format: .json)
        return try .init(logicalID: binding.logicalID, reference: binding.reference, availability: binding.availability)
    }

    private func electricalRequest(widthDBU: Int64?, root: URL, store: XcircuiteWorkspaceStore, runID: String) async throws -> ElectricalSignoffRequest {
        let layer = LayoutLayerID(name: "M1", purpose: "drawing"), net = LayoutNet(name: "VDD")
        // The synthetic source explicitly declares material and current. It is
        // a uniform-sheet law fixture, not foundry or production qualification.
        let route = LayoutShape(layer: layer, netID: net.id, geometry: .path(.init(points: [.zero, .init(x: 10, y: 0)],
            width: Double(widthDBU ?? 1_000) / 1_000, endCap: .extend)))
        let cell = LayoutCell(name: "top", shapes: [route], pins: [.init(name: "VDD", position: .zero, size: .init(width: 0.1, height: 0.1), layer: layer, netID: net.id)], nets: [net])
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
            pdk: .init(manifest: pdkBinding.reference, manifestLocator: .init(location: try .init(workspaceRelativePath: pdkBinding.sourcePath), role: .input, kind: .technology, format: .json),
                       processID: pdk.processID, version: pdk.version, digest: pdkBinding.reference.digest.hexadecimalValue),
            parasitics: parasiticBinding.reference, topologyProfileArtifact: profileBinding.reference, processRuleArtifact: processBinding.reference,
            configuration: .init(requiredAxes: [.powerIntegrity]))
    }

    private func projected(_ geometry: LayoutGeometry) throws -> PhysicalDesignSnapshot {
        let net = LayoutNet(name: "VDD")
        let cell = LayoutCell(name: "top", shapes: [.init(layer: .init(name: "M1", purpose: "drawing"), netID: net.id, geometry: geometry)], nets: [net])
        return try ElectricalStandardLayoutSnapshotBuilder().build(document: .init(name: "actual", cells: [cell], topCellID: cell.id),
            technology: .standard(), sourceFormat: "developer-geometry")
    }

    private func footprint(_ segment: PhysicalDesignSnapshot.RouteSegment) throws -> PhysicalDesignSnapshot.Rect {
        let half = try #require(segment.widthDBU) / 2
        return .init(x: min(segment.x1, segment.x2) - half, y: min(segment.y1, segment.y2) - half,
                     width: abs(segment.x2 - segment.x1) + 2 * half, height: abs(segment.y2 - segment.y1) + 2 * half)
    }
}
