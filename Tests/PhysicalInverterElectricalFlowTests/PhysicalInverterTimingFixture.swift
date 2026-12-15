import CircuiteFoundation
import DesignFlowKernel
import Foundation
import PDKCore
import PhysicalInverterCharacterizationSupport
import STAEngine
import Testing
import TimingCore
import Xcircuite

struct PhysicalInverterTimingFixture: Sendable {
    let characterization: PhysicalInverterCharacterizationFixture.Manifest
    let characterizedLibrary: CharacterizedTimingLibrary
    let tables: [TimingLUT]
    let inputSlew: Double
    let externalLoad = 50e-15
    let maximumMeasuredLoad: Double
    let designBinding: FlowArtifactBinding
    let libraryBinding: FlowArtifactBinding
    let pdkBinding: FlowArtifactBinding
    let pdkDigest: String
    let processID = "sample-process"
    let pdkVersion = "analytical-fixture-v1"
    let cornerID = "fixture_nominal"

    static func prepare(electrical: PhysicalInverterElectricalFixture,
        store: XcircuiteWorkspaceStore) async throws -> Self {
        let destination = electrical.root.appending(path: "characterization", directoryHint: .isDirectory)
        let characterization = try await PhysicalInverterCharacterizationFixture.characterize(
            masterRoot: electrical.root, baseline: electrical.master, destination: destination,
            coreSpiceSourceRevision: PhysicalInverterCharacterizationFixture.implementationIdentity())
        let validated = try PhysicalInverterCharacterizationFixture.validateRetained(at: destination)
        #expect(validated.semanticDigest == characterization.semanticDigest)
        #expect(characterization.masterDigests == electrical.master.contentDigests)
        let bytes = try Data(contentsOf: destination.appending(path: "INV.lib"))
        let parsed = try LibertyParser().parse(bytes)
        let library = try LibertyParser().parseCharacterized(bytes, cellNames: ["INV"], propagationCellNames: ["INV"])
        let timingCell = try parsed.cell(named: "INV")
        try #require(Set(timingCell.pins.map(\.name)) == Set(["in", "out"]))
        let arcs = timingCell.arcs(from: "in", to: "out")
        #expect(arcs.count == 1)
        let arc = try #require(arcs.first)
        #expect(arc.sense == .negativeUnate)
        let tables = [arc.delayRise, arc.delayFall, arc.transitionRise, arc.transitionFall]
        let minimumSlew = try #require(tables.map { $0.inputSlews.first }.compactMap { $0 }.max())
        let maximumSlew = try #require(tables.map { $0.inputSlews.last }.compactMap { $0 }.min())
        let maximumLoad = try #require(tables.map { $0.outputLoads.last }.compactMap { $0 }.min())
        #expect(minimumSlew > 0 && minimumSlew < maximumSlew)
        let inputSlew = (minimumSlew + maximumSlew) / 2
        let design = TimingDesign(topDesignName: "TOP", ports: [
            .init(name: "in", direction: .input), .init(name: "out", direction: .output),
            .init(name: "vdd", direction: .bidirectional), .init(name: "vss", direction: .bidirectional)
        ], instances: [.init(name: "U1", cell: "INV", connections: [
            "in": "in", "out": "out"
        ])], nets: PhysicalInverterElectricalFixture.portNames.map {
            .init(name: $0, capacitance: $0 == "out" ? 50e-15 : 0)
        })
        try PhysicalInverterCharacterizationFixture.encode(design)
            .write(to: electrical.root.appending(path: "timing-design.json"), options: .atomic)
        let manifest = makeManifest(electrical: electrical, library: bytes)
        #expect(manifest.validate().isValid, "\(manifest.validate().findings)")
        let pdkBytes = try PDKManifestCodec.encode(manifest)
        try pdkBytes.write(to: electrical.root.appending(path: "pdk.json"), options: .atomic)
        return try await Self(characterization: characterization, characterizedLibrary: library,
            tables: tables, inputSlew: inputSlew, maximumMeasuredLoad: maximumLoad,
            designBinding: store.makeArtifactBinding(forProjectRelativePath: "timing-design.json",
                logicalID: "original-inverter-timing-design", role: .input, kind: .netlist, format: .json),
            libraryBinding: store.makeArtifactBinding(forProjectRelativePath: "characterization/INV.lib",
                logicalID: "measured-inverter-liberty", role: .input, kind: .timingLibrary, format: .liberty),
            pdkBinding: store.makeArtifactBinding(forProjectRelativePath: "pdk.json",
                logicalID: "exact-sample-pdk", role: .input, kind: .technology, format: .json),
            pdkDigest: PhysicalInverterCharacterizationFixture.digest(pdkBytes))
    }

    private static func makeManifest(electrical: PhysicalInverterElectricalFixture, library: Data) -> PDKManifest {
        let assetID = "measured-inverter-liberty"
        let cornerID = "fixture_nominal"
        let terminals: [PDKDeviceTerminal] = [
            .init(name: "drain", role: .bidirectional, order: 0), .init(name: "gate", role: .input, order: 1),
            .init(name: "source", role: .bidirectional, order: 2), .init(name: "bulk", role: .bulk, order: 3)
        ]
        func purpose(_ name: String) -> PDKLayerPurpose {
            switch name {
            case "ACTIVE": .diffusion
            case "POLY": .poly
            case "NIMP", "PIMP": .implant
            case "NWELL": .well
            case "CONTACT": .contact
            case "VIA1": .via
            case "M1", "M2": .metal
            default: .drawing
            }
        }
        return PDKManifest(processID: "sample-process", version: "analytical-fixture-v1",
            displayName: "Nonproduction sample-process analytical INV",
            assets: [.init(assetID: assetID, role: .liberty, path: "characterization/INV.lib",
                kind: .timingLibrary, format: .liberty,
                sha256: PhysicalInverterCharacterizationFixture.digest(library), byteCount: Int64(library.count),
                cornerIDs: [cornerID], metadata: ["scope": "nonproduction-analytical-fixture-nominal"])],
            layers: electrical.master.technology.layers.map {
                .init(layerID: $0.id.name, name: $0.id.name, number: $0.gdsLayer,
                    purpose: purpose($0.id.name), isRoutingLayer: $0.id.name == "M1" || $0.id.name == "M2")
            }, devices: ["nmos", "pmos"].map {
                .init(deviceID: $0, modelName: $0, terminals: terminals, parameterNames: ["w", "l"])
            }, corners: [.init(cornerID: cornerID,
                pvt: .init(process: .init(name: "sample-analytical", nominal: true), voltage: 3.3, temperatureCelsius: 27),
                assetIDs: [assetID], viewMappings: ["liberty": assetID])],
            crossViewMappings: [.init(mappingID: "inverter-liberty", view: .liberty, assetID: assetID,
                logicalNames: ["INV"], physicalNames: ["INV"], cornerIDs: [cornerID])],
            metadata: ["scope": "nonproduction-analytical-fixture-nominal", "qualification": "none"])
    }

    func checkOperatingPoint(load: Double) throws {
        for edge in [TimingEdge.rise, .fall] {
            let sample = try characterizedLibrary.evaluate(cell: "INV", fromPin: "in", toPin: "out",
                edge: edge, inputSlew: inputSlew, outputLoad: load)
            #expect(sample.delay.isFinite && sample.delay > 0)
            #expect(sample.outputSlew.isFinite && sample.outputSlew > 0)
        }
    }

    func makeExecutor(electrical: PhysicalInverterElectricalFixture,
        store: XcircuiteWorkspaceStore) async throws -> TimingSTAFlowStageExecutor {
        // The native SDC parser uses nanoseconds; Liberty admission and PEX use SI seconds/farads.
        let source = """
        # Nonproduction sample-process INV; measured common-grid input slew, nanosecond time units.
        set_input_transition \(inputSlew / 1e-9) [all_inputs]
        set_output_delay -max 1 [get_ports out]

        """
        try Data(source.utf8).write(to: electrical.root.appending(path: "timing-constraints.sdc"), options: .atomic)
        let constraints = try await store.makeArtifactBinding(forProjectRelativePath: "timing-constraints.sdc",
            logicalID: "measured-inverter-constraints", role: .input, kind: .constraint, format: .sdc)
        return TimingSTAFlowStageExecutor(inputs: .init(design: .artifact(designBinding),
            libraries: [.init(input: .artifact(libraryBinding), cornerIDs: [cornerID])],
            constraints: .artifact(constraints), pdkManifest: .artifact(pdkBinding),
            parasitics: .stageArtifact(.init(stageID: "pex.extract",
                artifactID: "sta-spef-roundtrip-fixture_nominal", kind: .parasitics, format: .spef)),
            topDesignName: "TOP", processID: processID, pdkVersion: pdkVersion, pdkDigest: pdkDigest,
            modeIDs: ["sample_nominal"], cornerIDs: [cornerID], analysisKinds: [.setup], requiresPostLayoutInputs: true,
            maximumInputBytes: 16 * 1024 * 1024))
    }
}
