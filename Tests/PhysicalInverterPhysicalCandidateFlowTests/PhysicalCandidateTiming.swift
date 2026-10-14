import CircuiteFoundation
import DesignFlowKernel
import Foundation
import LayoutCore
import PDKCore
import PhysicalInverterCharacterizationSupport
import PhysicalInverterTestSupport
import STAEngine
import Testing
import TimingCore
import Xcircuite

struct PhysicalCandidateTiming: Sendable {
    let manifest: PDKManifest
    let design: FlowArtifactBinding
    let constraints: FlowArtifactBinding
    let pdk: FlowArtifactBinding
    let library: FlowArtifactBinding
    let characterized: CharacterizedTimingLibrary
    let tables: [TimingLUT]
    let slew: Double
    static let externalLoad = 50e-15

    static func prepare(root: URL, master: PhysicalInverterMasterFixture, store: XcircuiteWorkspaceStore) async throws -> Self {
        let destination = root.appending(path: "characterization")
        let measurement = try await PhysicalInverterCharacterizationFixture.characterize(masterRoot: root, baseline: master,
            destination: destination, coreSpiceSourceRevision: PhysicalInverterCharacterizationFixture.implementationIdentity())
        #expect(try PhysicalInverterCharacterizationFixture.validateRetained(at: destination).semanticDigest == measurement.semanticDigest)
        #expect(measurement.masterDigests == master.contentDigests)
        let bytes = try Data(contentsOf: destination.appending(path: "INV.lib"))
        let parsed = try LibertyParser().parse(bytes)
        let timingCell = try parsed.cell(named: "INV")
        try #require(Set(timingCell.pins.map(\.name)) == Set(["in", "out"]))
        let arc = try #require(timingCell.arcs(from: "in", to: "out").first)
        #expect(arc.sense == .negativeUnate)
        let tables = [arc.delayRise, arc.delayFall, arc.transitionRise, arc.transitionFall]
        let low = try #require(tables.compactMap { $0.inputSlews.first }.max())
        let high = try #require(tables.compactMap { $0.inputSlews.last }.min())
        let slew = (low + high) / 2
        let designValue = TimingDesign(topDesignName: "TOP", ports: [
            .init(name: "in", direction: .input), .init(name: "out", direction: .output),
            .init(name: "vdd", direction: .bidirectional), .init(name: "vss", direction: .bidirectional)
        ], instances: [.init(name: "U1", cell: "INV", connections: ["in": "in", "out": "out"])],
            nets: PhysicalCandidateFixture.ports.map { .init(name: $0, capacitance: $0 == "out" ? externalLoad : 0) })
        let design = try await store.persistProjectArtifact(content: PhysicalInverterCharacterizationFixture.encode(designValue),
            logicalID: "same-inverter-timing-design", relativePath: ArtifactRelativePath(segments: ["timing-design.json"]),
            descriptor: .init(role: .input, kind: .netlist, format: .json), mode: .immutable)
        let source = "set_input_transition \(slew / 1e-9) [all_inputs]\nset_output_delay -max 1 [get_ports out]\n"
        let constraints = try await store.persistProjectArtifact(content: Data(source.utf8), logicalID: "same-inverter-constraints",
            relativePath: ArtifactRelativePath(segments: ["constraints.sdc"]), descriptor: .init(role: .input, kind: .constraint, format: .sdc), mode: .immutable)
        let m1 = try #require(master.technology.layers.first { $0.id.name == "M1" })
        let rule = try #require(master.technology.ruleSet(for: m1.id))
        let tech = """
        VERSION 5.8 ;
        UNITS DATABASE MICRONS 1000 ; END UNITS
        LAYER M1 TYPE ROUTING ; DIRECTION HORIZONTAL ;
        PITCH \(0.24 + rule.minSpacing) ; OFFSET 0 ; WIDTH \(rule.minWidth) ; SPACING \(rule.minSpacing) ; END M1
        END LIBRARY
        """
        try Data(tech.utf8).write(to: root.appending(path: "technology.lef"))
        let originalSPICE = try Data(contentsOf: root.appending(path: "master.spice"))
        let completeSPICE = originalSPICE + Data("\n.end\n".utf8)
        try completeSPICE.write(to: root.appending(path: "library.spice"))
        #expect(completeSPICE.prefix(originalSPICE.count) == originalSPICE)
        let descriptions: [(String, String, PDKAssetRole, ArtifactKind, ArtifactFormat)] = [
            ("tech", "technology.lef", .technology, .technology, .lef),
            ("cells", "cells.lef", .cell, .technology, .lef),
            ("mask", "master.gds", .gdsii, .layout, .gdsii),
            ("spice", "library.spice", .spice, .model, .spice),
            ("liberty", "characterization/INV.lib", .liberty, .timingLibrary, .liberty)
        ]
        let assets = try descriptions.map { id, path, role, kind, format -> PDKAssetReference in
            let content = try Data(contentsOf: root.appending(path: path))
            return .init(assetID: id, role: role, path: path, kind: kind, format: format,
                sha256: PhysicalInverterCharacterizationFixture.digest(content), byteCount: Int64(content.count),
                cornerIDs: id == "liberty" ? ["fixture_nominal"] : [])
        }
        let terminals: [PDKDeviceTerminal] = [.init(name: "drain", role: .bidirectional, order: 0),
            .init(name: "gate", role: .input, order: 1), .init(name: "source", role: .bidirectional, order: 2), .init(name: "bulk", role: .bulk, order: 3)]
        let manifest = PDKManifest(processID: "sample-process", version: "analytical-fixture-v1",
            assets: assets, layers: master.technology.layers.map { layer in
                .init(layerID: layer.id.name, name: layer.id.name, number: layer.gdsLayer,
                    purpose: layer.id.name == "M1" || layer.id.name == "M2" ? .metal : .drawing,
                    isRoutingLayer: layer.id.name == "M1")
            }, devices: ["nmos", "pmos"].map { .init(deviceID: $0, modelName: $0, terminals: terminals, parameterNames: ["w", "l"]) },
            corners: [.init(cornerID: "fixture_nominal", pvt: .init(process: .init(name: "sample-analytical", nominal: true),
                voltage: 3.3, temperatureCelsius: 27), assetIDs: ["liberty"], viewMappings: ["liberty": "liberty"])],
            crossViewMappings: [
                .init(mappingID: "technology", view: .lef, assetID: "tech", layerIDs: ["M1"]),
                .init(mappingID: "cells", view: .lef, assetID: "cells", logicalNames: ["INV"], physicalNames: ["INV"], layerIDs: ["M1"]),
                .init(mappingID: "mask", view: .gdsii, assetID: "mask", logicalNames: ["INV"], physicalNames: ["INV"], layerIDs: ["M1"]),
                .init(mappingID: "spice", view: .spice, assetID: "spice", logicalNames: ["INV"], physicalNames: ["INV"]),
                .init(mappingID: "measured-liberty", view: .liberty, assetID: "liberty", logicalNames: ["INV"], physicalNames: ["INV"], cornerIDs: ["fixture_nominal"])
            ], metadata: ["scope": "nonproduction-analytical-fixture-nominal", "qualification": "none"])
        try #require(manifest.validate().isValid, "\(manifest.validate().findings)")
        let pdk = try await store.persistProjectArtifact(content: PDKManifestCodec.encode(manifest), logicalID: "same-inverter-pdk",
            relativePath: ArtifactRelativePath(segments: ["pdk.json"]), descriptor: .init(role: .input, kind: .technology, format: .json), mode: .immutable)
        let library = try await store.makeArtifactBinding(forProjectRelativePath: "characterization/INV.lib",
            logicalID: "measured-inverter-liberty", role: .input, kind: .timingLibrary, format: .liberty)
        return Self(manifest: manifest, design: design, constraints: constraints, pdk: pdk, library: library,
            characterized: try LibertyParser().parseCharacterized(bytes, cellNames: ["INV"], propagationCellNames: ["INV"]), tables: tables, slew: slew)
    }

    var inputs: TimingSTAFlowInputs {
        .init(design: .artifact(design), libraries: [.init(input: .artifact(library), cornerIDs: ["fixture_nominal"])],
            constraints: .artifact(constraints), pdkManifest: .artifact(pdk), parasitics: .stageArtifact(.init(stageID: "pex.extract",
                artifactID: "canonical-spef-roundtrip-fixture_nominal", kind: .parasitics, format: .spef)),
            topDesignName: "TOP", processID: manifest.processID, pdkVersion: manifest.version,
            pdkDigest: pdk.reference.digest.hexadecimalValue, modeIDs: ["sample_nominal"], cornerIDs: ["fixture_nominal"],
            analysisKinds: [.setup], requiresPostLayoutInputs: true, maximumInputBytes: 16 * 1024 * 1024)
    }

    func check(load: Double) throws {
        for edge in [TimingEdge.rise, .fall] {
            let value = try characterized.evaluate(cell: "INV", fromPin: "in", toPin: "out", edge: edge, inputSlew: slew, outputLoad: load)
            #expect(value.delay > 0 && value.outputSlew > 0)
        }
    }
}
