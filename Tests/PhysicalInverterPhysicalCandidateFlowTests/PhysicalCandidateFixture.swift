import CircuiteFoundation
import DesignFlowKernel
import Foundation
import LayoutCore
import LayoutIO
import LayoutLVSExtraction
import LogicIR
import LogicDesignSerialization
import PDKCore
import PDKStandardViews
import PEXCore
import PhysicalDesignCore
import PhysicalInverterCharacterizationSupport
import PhysicalInverterElectricalTestSupport
import PhysicalInverterTestSupport
import Testing
import ToolQualification
import Xcircuite

struct PhysicalCandidateFixture: Sendable {
    static let ports = ["in", "out", "vdd", "vss"]
    let root: URL
    let retainsOutput: Bool
    let master: PhysicalInverterMasterFixture
    let store: XcircuiteWorkspaceStore
    let timing: PhysicalCandidateTiming
    let law: SampleInverterElectricalLaw
    let calibration: FlowArtifactBinding
    let electricalTechnology: FlowArtifactBinding
    let bindings: [String: FlowArtifactBinding]
    let profileID: String

    struct Produced: Sendable {
        let runID: String
        let verified: XcircuiteVerifiedImportStageResult
        let result: PhysicalDesignResult
        let snapshot: PhysicalDesignSnapshot
        let snapshotBinding: FlowArtifactBinding
        let def: FlowArtifactBinding
        let manifest: FlowArtifactBinding
        let request: FlowArtifactBinding
        let domainResult: FlowArtifactBinding
        let derived: FlowArtifactBinding
        let derivation: ElectricalStandardLayoutDerivation
    }

    static func write() async throws -> Self {
        let retained = ProcessInfo.processInfo.environment["LSI_SAME_CANDIDATE_OUTPUT_ROOT"]
        let parent = retained.map { URL(filePath: $0, directoryHint: .isDirectory) } ?? FileManager.default.temporaryDirectory
        let root = parent.appending(path: "same-inverter-candidates-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let master = try PhysicalInverterMasterFixture.write(to: root)
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let timing = try await PhysicalCandidateTiming.prepare(root: root, master: master, store: store)
        let law = SampleInverterElectricalLaw(masterDigests: master.contentDigests)
        let calibration = try await store.persistProjectArtifact(content: PhysicalInverterCharacterizationFixture.encode(law),
            logicalID: "sample-law-calibration", relativePath: ArtifactRelativePath(segments: ["sample-law-calibration.json"]),
            descriptor: .init(role: .input, kind: ArtifactKind(rawValue: PEXArtifactKind.calibrationInput.foundationRawValue), format: .raw), mode: .immutable)
        let technology = try law.technology(calibration: calibration.reference.id)
        let electrical = try await store.persistProjectArtifact(content: PhysicalInverterCharacterizationFixture.encode(technology),
            logicalID: "sample-electrical-technology", relativePath: ArtifactRelativePath(segments: ["sample-electrical-technology.json"]),
            descriptor: .init(role: .input, kind: .technology, format: .json), mode: .immutable)
        let top = Data(".subckt TOP in out vdd vss\nXU1 in out vdd vss INV\n.ends TOP\n\n".utf8)
        try (top + Data(contentsOf: root.appending(path: "master.spice"))).write(to: root.appending(path: "top.spice"))
        let deck = Data("generated-mos-fixture-deck-v1".utf8)
        try deck.write(to: root.appending(path: "extraction.deck"))
        let template = GeneratedMOSLayoutExtractionProfileFactory().makeProfile()
        let profile = LayoutExtractionProcessProfile(processID: template.processID, processProfileID: template.processProfileID,
            extractionDeckDigest: PhysicalInverterCharacterizationFixture.digest(deck), deckUseScope: template.deckUseScope,
            parameterValueConvention: template.parameterValueConvention, conductorLayers: template.conductorLayers,
            connectionRules: template.connectionRules, mosRules: template.mosRules)
        try PhysicalInverterCharacterizationFixture.encode(profile).write(to: root.appending(path: "extraction-profile.json"))
        var bindings: [String: FlowArtifactBinding] = [:]
        let inputs: [(String, String, ArtifactKind, ArtifactFormat)] = [
            ("mask", "master.gds", .layout, .gdsii), ("cells", "cells.lef", .technology, .lef),
            ("tech", "technology.lef", .technology, .lef), ("technology", "technology.json", .technology, .json),
            ("technology-ir", "technology-ir.json", .technology, .json), ("top-spice", "top.spice", .netlist, .spice),
            ("profile", "extraction-profile.json", .technology, .json), ("deck", "extraction.deck", .ruleDeck, .unknown)
        ]
        for (id, path, kind, format) in inputs {
            bindings[id] = try await store.makeArtifactBinding(forProjectRelativePath: path,
                logicalID: id, role: .input, kind: kind, format: format)
        }
        return Self(root: root, retainsOutput: retained != nil, master: master, store: store, timing: timing,
            law: law, calibration: calibration, electricalTechnology: electrical, bindings: bindings,
            profileID: template.processProfileID)
    }

    func binding(_ name: String) throws -> FlowArtifactBinding { try #require(bindings[name]) }

    func run(_ runID: String, executors: [any FlowStageExecutor], stages: [FlowStageDefinition],
        expectedStatus: FlowRunStatus = .succeeded) async throws -> FlowRunResult {
        let runtime = try XcircuiteFlowRuntime(toolRegistry: ToolRegistry(), healthResults: [:], executors: executors, workspaceStore: store)
        let workspace = try FlowWorkspaceID(rawValue: await store.loadManifest().identity.projectID)
        let result = try await runtime.run(request: .init(workspaceID: workspace, runID: runID,
            intent: "Retain actual nonproduction same-inverter physical source evidence", stages: stages))
        try #require(result.status == expectedStatus, "Unexpected native flow status: \(result.stages.map(\.diagnostics))")
        return result
    }

    func initialSnapshot() async throws -> PhysicalDesignSnapshot {
        func coordinate(_ value: Double) throws -> Int64 {
            let scaled = try master.document.units.scale.databaseUnits(forMicrometers: value)
            let restored = master.document.units.scale.micrometers(forDatabaseUnits: scaled)
            try #require(abs(restored - value) <= max(restored.ulp, value.ulp) * 4)
            return scaled
        }
        let width = try coordinate(master.size.width), height = try coordinate(master.size.height)
        let layer = try #require(master.technology.layers.first { $0.id.name == "M1" }).gdsLayer
        let technology = try binding("tech")
        let inspection = try await LocalPDKStandardViewInspector().execute(.init(runID: "inspect-top-port-grid",
            inputs: [technology.localLocator()], format: .lef, assetID: "tech", expectedLayerNames: ["M1"],
            projectRootPath: root.path))
        try #require(inspection.status == .completed, "\(inspection.diagnostics)")
        let observed = try #require(inspection.payload.inspection)
        #expect(observed.sourceArtifact == technology.reference)
        let document = try #require(observed.lefDocument)
        let m1 = try #require(document.layers.first { $0.name == "M1" })
        try #require(m1.direction?.rawValue.lowercased() == "horizontal")
        let pitch = try coordinate(#require(m1.pitch?.y))
        let offset = try coordinate(#require(m1.offset?.y))
        try #require(pitch > 0 && offset >= 0)
        let core = PhysicalDesignSnapshot.Rect(x: -120, y: 0, width: 40_240, height: 30_000)
        var pins: [PhysicalDesignSnapshot.Pin] = []
        var nets: [PhysicalDesignSnapshot.Net] = []
        for name in Self.ports {
            let port = try #require(master.ports[name])
            let x = try coordinate(port.center.x) + 10_000, y = try coordinate(port.center.y) + 10_000
            let minimumCenter = max(try coordinate(port.minY) + 10_000 + 120, core.y + 120)
            let maximumCenter = min(try coordinate(port.maxY) + 10_000 - 120, core.y + core.height - 120)
            try #require(y >= offset && minimumCenter <= maximumCenter)
            let lowerTrack = offset + ((y - offset) / pitch) * pitch
            let candidates = [lowerTrack, lowerTrack + pitch].filter { $0 >= minimumCenter && $0 <= maximumCenter }
            let topY = try #require(candidates.min { abs($0 - y) == abs($1 - y) ? $0 < $1 : abs($0 - y) < abs($1 - y) })
            #expect((topY - offset).isMultiple(of: pitch))
            #expect(topY - 120 >= (try coordinate(port.minY) + 10_000))
            #expect(topY + 120 <= (try coordinate(port.maxY) + 10_000))
            #expect(try coordinate(port.size.width) >= 240)
            let end: Int64 = name == "out" ? 30_000 : 0
            let direction = name == "in" ? "input" : name == "out" ? "output" : "inout"
            pins.append(.init(id: "U1/" + name, cellID: "U1", name: name, x: x, y: y, netID: name,
                direction: direction, accessLayer: layer))
            pins.append(.init(id: "TOP/" + name, name: name, x: end, y: topY, netID: name,
                direction: direction, accessLayer: layer, topPort: .init(rectangle: .init(x: -120, y: -120, width: 240, height: 240),
                    layer: layer, placementX: end, placementY: topY, orientation: .n, placementStatus: .placed,
                    use: name == "vdd" ? .power : name == "vss" ? .ground : .signal)))
            nets.append(.init(id: name, pinIDs: ["U1/" + name, "TOP/" + name], routingClass: .special, defUse: nil))
        }
        return PhysicalDesignSnapshot(topCell: "TOP", unitsPerMicron: 1000, die: core, core: core,
            rows: [.init(id: "row", originX: 0, originY: 10_000, siteWidth: 100, height: height, siteCount: 400, siteName: "core")],
            cells: [.init(id: "U1", master: "INV", x: 10_000, y: 10_000, width: width, height: height, placed: true)],
            pins: pins, nets: nets, routes: [])
    }

    func route(name: String, base: PhysicalDesignSnapshot?, delta: Int64,
        maximumChecks: Int?, expectedStatus: FlowRunStatus) async throws -> FlowRunResult {
        let runID = "source-" + name
        let design = try PhysicalDesignArtifactBinding(logicalID: timing.design.logicalID, reference: timing.design.reference, availability: timing.design.availability)
        let constraints = try PhysicalDesignArtifactBinding(logicalID: timing.constraints.logicalID, reference: timing.constraints.reference, availability: timing.constraints.availability)
        let pdk = try PhysicalDesignArtifactBinding(logicalID: timing.pdk.logicalID, reference: timing.pdk.reference, availability: timing.pdk.availability)
        let tech = try PhysicalDesignArtifactBinding(logicalID: (binding("tech")).logicalID, reference: (binding("tech")).reference, availability: (binding("tech")).availability)
        let cells = try PhysicalDesignArtifactBinding(logicalID: (binding("cells")).logicalID, reference: (binding("cells")).reference, availability: (binding("cells")).availability)
        let layer = try #require(master.technology.layers.first { $0.id.name == "M1" }).gdsLayer
        var configuration = PhysicalDesignConfiguration(dieWidth: 40_240, dieHeight: 30_000, coreMargin: 0,
            rowHeight: try master.document.units.scale.databaseUnits(forMicrometers: master.size.height), siteWidth: 100,
            preferredRoutingLayers: [layer], maximumRoutingLayer: layer, powerNetNames: ["vdd", "vss"],
            ecoAction: .moveCell, ecoTargetCellID: "U1", ecoDeltaX: delta, ecoDeltaY: 0,
            implementationConstraints: .init(routeWidth: 240, routeSpacing: 240))
        configuration.maximumRoutingCandidateChecks = maximumChecks
        let reference = try PDKReference(manifest: pdk.reference, manifestLocator: try timing.pdk.localLocator(),
            processID: timing.manifest.processID, version: timing.manifest.version)
        let source: PhysicalDesignSnapshot
        if let base { source = base } else { source = try await initialSnapshot() }
        if base == nil { #expect(source.routes.isEmpty) }
        let template = PhysicalDesignRequest(runID: runID, inputBindings: [design, constraints, pdk, tech, cells],
            design: .init(artifact: design.reference, topDesignName: "TOP", designDigest: design.reference.digest.hexadecimalValue),
            constraints: constraints, requestedModeIDs: ["sample_nominal"], pdk: reference,
            stage: base == nil ? .globalRouting : .timingECO, configuration: configuration,
            initialSnapshot: source, processAssets: ["tech": tech, "cells": cells])
        let ecoPath = "\(name)-eco-request.json", routePath = "\(name)-route-request.json"
        try PhysicalDesignJSONCodec().encode(template).write(to: root.appending(path: ecoPath))
        var route = template
        route.stage = .globalRouting
        try PhysicalDesignJSONCodec().encode(route).write(to: root.appending(path: routePath))
        var executors: [any FlowStageExecutor] = []
        var stages: [FlowStageDefinition] = []
        if base != nil {
            executors.append(PhysicalDesignFlowStageExecutor.local(stageID: "physical.eco", requestInput: .path(ecoPath)))
            stages.append(.init(stageID: "physical.eco", displayName: "Move the original inverter"))
        }
        executors.append(PhysicalDesignFlowStageExecutor.local(stageID: "physical.global-route", requestInput: .path(routePath),
            inputLayoutInput: base == nil ? nil : .stageArtifact(.init(stageID: "physical.eco",
                artifactID: "physical.timing_eco.snapshot", kind: .layout, format: .json))))
        stages.append(.init(stageID: "physical.global-route", displayName: "Route four source SPECIALNETS at exact width 240"))
        return try await run(runID, executors: executors, stages: stages, expectedStatus: expectedStatus)
    }

    func produce(name: String, base: PhysicalDesignSnapshot?, delta: Int64) async throws -> Produced {
        let produced = try await route(name: name, base: base, delta: delta,
            maximumChecks: nil, expectedStatus: .succeeded)
        let runID = produced.runID
        let stage = try #require(produced.stages.last)
        let verified = try await XcircuiteRetainedImportStageResultResolver(workspaceStore: store).resolve(
            runID: runID, stageID: "physical.global-route", maximumReferencedArtifactByteCount: 16 * 1_024 * 1_024)
        let domain = try #require(stage.artifacts.first { $0.logicalID == "physical.global-route-domain-result" })
        let result = try JSONDecoder.physical.decode(PhysicalDesignResult.self, from: await store.verifiedData(for: domain))
        let snapshotBinding = try #require(stage.artifacts.first { $0.reference == result.payload.physicalDesign?.layoutArtifact.reference })
        let snapshot = try JSONDecoder.physical.decode(PhysicalDesignSnapshot.self, from: await store.verifiedData(for: snapshotBinding))
        let def = try #require(stage.artifacts.first { $0.format == .def })
        let manifest = try #require(stage.artifacts.first { $0.reference == result.payload.runManifest?.reference })
        let request = try #require(stage.artifacts.first { $0.logicalID == "physical.global-route-request" })
        #expect(snapshot.nets.count == 4 && snapshot.nets.allSatisfy { $0.routingClass == .special && $0.defUse == nil })
        #expect(snapshot.routes.count == 4 && snapshot.routes.flatMap(\.segments).allSatisfy { $0.widthDBU == 240 })
        if let base {
            let before = try #require(base.cells.first), after = try #require(snapshot.cells.first)
            #expect(after.x == before.x + delta && after.y == before.y && after.master == "INV")
            let eco = try #require(produced.stages.first { $0.stageID == "physical.eco" })
            #expect(eco.status == .succeeded)
        }
        let projection = ElectricalStandardLayoutImportFlowStageExecutor(layoutInput: .artifact(def), layoutFormat: .def,
            technologyInput: .artifact(try binding("technology-ir")), technologyFormat: .json,
            standardCellLibraryInput: .artifact(try binding("cells")), standardCellLibraryMaskInput: .artifact(try binding("mask")),
            derivedGDSByteLimit: 1_048_576, topCellName: "TOP")
        let projected = try await run("projection-" + name, executors: [projection], stages: [
            .init(stageID: projection.stageID, displayName: "Derive the original full-mask TOP/U1")])
        let layout = try #require(projected.stages.first)
        let gds = try #require(layout.artifacts.first { $0.logicalID == "electrical-standard-derived-gds" })
        let derivationBinding = try #require(layout.artifacts.first { $0.logicalID == "electrical-standard-layout-derivation" })
        let derivation = try JSONDecoder().decode(ElectricalStandardLayoutDerivation.self, from: await store.verifiedData(for: derivationBinding))
        try derivation.validate()
        #expect(derivation.inputArtifacts.contains { $0.reference == def.reference })
        #expect(derivation.output == gds)
        return Produced(runID: runID, verified: verified, result: result, snapshot: snapshot,
            snapshotBinding: snapshotBinding, def: def, manifest: manifest, request: request, domainResult: domain,
            derived: gds, derivation: derivation)
    }

    func originals() throws {
        for (path, digest) in master.contentDigests {
            #expect(PhysicalInverterCharacterizationFixture.digest(try Data(contentsOf: root.appending(path: path))) == digest)
        }
    }

    func cleanup() {
        if retainsOutput { return }
        do { try FileManager.default.removeItem(at: root) }
        catch { Issue.record("Candidate fixture cleanup failed: \(error)") }
    }
}

private extension JSONDecoder {
    static var physical: JSONDecoder { let value = JSONDecoder(); value.dateDecodingStrategy = .iso8601; return value }
}
