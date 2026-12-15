import DesignFlowKernel
import Foundation
import LayoutCore
import LayoutVerify
import PEXCore
import PEXNative
import PEXParsers
import PhysicalInverterCharacterizationSupport
import PhysicalInverterElectricalTestSupport
import PhysicalInverterTestSupport
import STAEngine
import Testing
import TimingCore
import Xcircuite

enum PhysicalInverterElectricalVerifier {
    struct PEXEvidence {
        let result: PEXRunResult
        let ir: ParasiticIR
        let canonical: FlowArtifactBinding
        let source: TimingParasitics
        let reduction: TimingLumpedParasitics
    }

    static func capture(_ fixture: PhysicalInverterElectricalFixture) throws {
        let prepared = try fixture.preparedInput()
        let snapshot = prepared.snapshot
        #expect(snapshot.electricalContext == .deviceAwareMOS)
        #expect(snapshot.coordinateUnits == fixture.configuration.expectedCoordinateUnits)
        #expect(snapshot.hierarchy.units == fixture.document.units)
        #expect(snapshot.hierarchy.units.scale == .nanometerGrid)
        #expect(snapshot.hierarchy.shapes == fixture.document.cells.flatMap(\.shapes))
        #expect(snapshot.hierarchy.vias == fixture.document.cells.flatMap(\.vias))
        #expect(fixture.document.cells.allSatisfy { $0.pins.isEmpty })
        #expect(Set(fixture.document.cells.flatMap(\.shapes).map { $0.layer.name })
            .isSuperset(of: ["ACTIVE", "POLY", "CONTACT", "M1", "NIMP", "PIMP", "NWELL"]))
        let m1 = LayoutLayerID(name: "M1", purpose: "drawing")
        let rule = try #require(fixture.master.technology.ruleSet(for: m1))
        let sourceScale = fixture.document.units.scale
        let grid = fixture.master.technology.grid
        let gridDBU = try sourceScale.databaseUnits(forMicrometers: grid)
        #expect(gridDBU > 0)
        let m1Shapes = fixture.document.cells.flatMap(\.shapes).filter { $0.layer == m1 }
        #expect(!m1Shapes.isEmpty)
        for shape in m1Shapes {
            let rectangle = try PhysicalInverterMasterFixture.exactSourceRectangle(for: shape)
            let width = min(rectangle.size.width, rectangle.size.height)
            #expect(width >= rule.minWidth - max(width.ulp, rule.minWidth.ulp) * 4)
            for value in [rectangle.minX, rectangle.minY, rectangle.maxX, rectangle.maxY] {
                let coordinate = try sourceScale.databaseUnits(forMicrometers: value)
                let restored = sourceScale.micrometers(forDatabaseUnits: coordinate)
                #expect(Int32(exactly: coordinate) != nil && coordinate.isMultiple(of: gridDBU))
                #expect(abs(restored - value) <= max(restored.ulp, value.ulp) * 4)
            }
        }
        #expect(snapshot.conductiveLayers == fixture.configuration.conductiveLayers)
        #expect(snapshot.components.count == 4 && snapshot.pins.count == 4)
        #expect(snapshot.opens.isEmpty && snapshot.shortComponentIndices.isEmpty)
        let scale = snapshot.coordinateUnits.scale
        close(scale.micrometers(forDatabaseUnits: Int64(fixture.configuration.maximumCellSpanDatabaseUnits)), 0.2)
        #expect(fixture.configuration.electrodeBindings.count == 4)
        #expect(fixture.configuration.version == 3 && prepared.netBindings.count == 4)
        try #require(prepared.netBindings.count == fixture.configuration.netBindings.count)
        for index in prepared.netBindings.indices {
            let binding = prepared.netBindings[index]
            let input = fixture.configuration.netBindings[index]
            #expect(input.selector == .supplemental(occurrenceIndex: 0, expectedCellName: "INV", netID: binding.netID))
            #expect(input.netName == binding.netName)
            let pin = try #require(snapshot.pins.first { $0.sourcePinIndex == index })
            #expect(pin.declaredNet == .init(occurrenceIndex: binding.occurrenceIndex, netID: binding.netID))
            #expect(pin.componentIndices.count == 1)
            let component = try #require(pin.componentIndices.first)
            #expect(snapshot.components[component].declaredNets == [try #require(pin.declaredNet)])
            #expect(snapshot.components[component].pinIndices == [index])
            #expect(!pin.footprintIndices.isEmpty)
            let name = PhysicalInverterElectricalFixture.portNames[index]
            let original = try #require(fixture.master.ports[name])
            let supplemental = fixture.configuration.supplementalPins[index].pin
            #expect(supplemental.position == original.center && supplemental.size == original.size)
            let electrode = fixture.configuration.electrodeBindings[index]
            #expect(electrode.pinIndex == index && electrode.terminal.netName.value == name && electrode.terminal.nodeName.value == name)
            #expect(electrode.faces.count == 1)
            let face = try #require(electrode.faces.first)
            let vertical = index >= 2
            #expect(face.side == (vertical ? .minX : .minY))
            close(scale.micrometers(forDatabaseUnits: Int64(face.coordinate)), vertical ? original.minX : original.minY)
            close(scale.micrometers(forDatabaseUnits: Int64(face.begin)), vertical ? original.minY : original.minX)
            close(scale.micrometers(forDatabaseUnits: Int64(face.end)), vertical ? original.maxY : original.maxX)
            close(scale.micrometers(forDatabaseUnits: Int64(face.end) - Int64(face.begin)),
                vertical ? original.size.height : original.size.width)
        }
        let devices = try DeviceExtractor().extract(document: fixture.document, tech: fixture.master.technology)
        #expect(devices.netlist.devices.count == 2)
        #expect(devices.netlist.devices.filter { $0.kind == .nmos }.count == 1)
        #expect(devices.netlist.devices.filter { $0.kind == .pmos }.count == 1)
        for device in devices.netlist.devices {
            #expect(device.terminals[.source] != device.terminals[.drain])
            close(device.parameters.width, 2)
            close(device.parameters.length, 0.18)
            #expect(device.parameters.multiplier == 1)
        }
        try fixture.verifyOriginals()
    }

    static func load<Value: Decodable>(_ type: Value.Type, id: String,
        stage: FlowStageResult, store: XcircuiteWorkspaceStore) async throws -> Value {
        let binding = try #require(stage.artifacts.first { $0.logicalID == id })
        return try JSONDecoder().decode(type, from: await store.verifiedData(for: binding))
    }

    static func pex(_ stage: FlowStageResult, fixture: PhysicalInverterElectricalFixture,
        store: XcircuiteWorkspaceStore) async throws -> PEXEvidence {
        #expect(stage.status == .succeeded, "\(stage.diagnostics)")
        #expect(stage.gates.contains { $0.gateID == "artifact-integrity" && $0.status == .passed })
        let result = try await load(PEXRunResult.self, id: "pex-run-result", stage: stage, store: store)
        #expect(result.status == .success, "\(result.artifactManifest.corners)")
        #expect(result.provenance.producer.identifier == "pex-native")
        #expect(result.artifactManifest.backendExecutions.first?.invocation.mode == .inProcess)
        let request = try await load(PEXRunRequest.self, id: "pex-request", stage: stage, store: store)
        #expect(request.options.sourceConnectivityPolicy == .warn)
        #expect(request.nativeInput?.calibrations.map(\.artifactID) == [fixture.calibrationID])
        let capturedConfig = try #require(stage.artifacts.first { $0.logicalID == "pex-native-configuration-input" })
        #expect(try JSONDecoder().decode(NativePEXConfiguration.self,
            from: await store.verifiedData(for: capturedConfig)) == fixture.configuration)
        let calibration = try #require(stage.artifacts.first { $0.reference.id == fixture.calibrationID })
        #expect(try await store.verifiedData(for: calibration)
            == Data(contentsOf: fixture.nativeReference.calibrations[0].url))
        #expect(result.artifactManifest.artifacts(kind: .calibrationInput).contains { $0.availability == .available })
        #expect(result.artifactManifest.artifacts(kind: .nativeConfigurationInput).contains { $0.availability == .available })
        let connectivityRecord = try #require(result.artifactManifest.artifacts(kind: .sourceConnectivityReport).first)
        let connectivityBinding = try #require(stage.artifacts.first { $0.logicalID == connectivityRecord.id.rawValue })
        let checker = try JSONDecoder().decode(PEXSourceConnectivityReport.self,
            from: await store.verifiedData(for: connectivityBinding))
        #expect(checker.status == .passed && checker.isSatisfied)
        #expect(checker.sourceNodeCount == 4 && checker.extractedPinNodeCount == 4 && checker.matchedPinNodeCount == 4)
        #expect(checker.unmatchedExtractedPinNodes.isEmpty && checker.sourceOnlyNodes.isEmpty && checker.diagnostics.isEmpty)
        #expect(!result.warnings.contains { $0.message.hasPrefix("Source-netlist connectivity:") })
        let ir = try #require(result.cornerResults.first?.ir)
        #expect(Set(ir.nets.map { $0.name.value }) == Set(PhysicalInverterElectricalFixture.portNames))
        for net in ir.nets {
            #expect(net.nodes.filter { $0.kind == .pin }.map { $0.name.value } == [net.name.value])
        }
        #expect(ir.elements.allSatisfy { $0.value.isFinite && $0.value > 0 })
        #expect(ir.elements.contains { $0.kind == .capacitor })
        #expect(ir.elements.contains { $0.kind == .coupling && $0.nodeA.netName == $0.nodeB?.netName })
        #expect(ir.elements.contains { $0.kind == .coupling && $0.nodeA.netName != $0.nodeB?.netName })
        #expect(ir.elements.filter { $0.kind == .resistor }.allSatisfy { $0.nodeA.netName == $0.nodeB?.netName })
        let raw = try #require(stage.artifacts.first { $0.logicalID == "spef-roundtrip-fixture_nominal" })
        let alias = try #require(stage.artifacts.first { $0.logicalID == "canonical-spef-roundtrip-fixture_nominal" })
        let canonical = try #require(stage.artifacts.first { $0.logicalID == "sta-spef-roundtrip-fixture_nominal" })
        #expect(raw.role == .output && alias.role == .primary && canonical.role == .primary)
        #expect(canonical.kind == .parasitics && canonical.format == .spef)
        #expect(raw.reference.id == alias.reference.id && raw.reference != alias.reference)
        #expect(raw.reference.id != canonical.reference.id && raw.path != canonical.path)
        let originalBytes = try await store.verifiedData(for: raw)
        #expect(try await store.verifiedData(for: alias) == originalBytes)
        let sourceBytes = try await store.verifiedData(for: canonical)
        let original = try SPEFPEXParser().parse(.init(format: .spef,
            fileURLs: [fixture.root.appending(path: raw.path)]),
            context: .init(cornerID: fixture.law.cornerID, runID: result.runID,
                topCell: "INV", technology: fixture.technology, options: .default))
        let roundtrip = try SPEFPEXParser().parse(.init(format: .spef,
            fileURLs: [fixture.root.appending(path: canonical.path)]),
            context: .init(cornerID: fixture.law.cornerID, runID: result.runID,
                topCell: "INV", technology: fixture.technology, options: .default))
        try operators(original: ir, roundtrip: original)
        try operators(original: ir, roundtrip: roundtrip)
        #expect(original.elements == roundtrip.elements)
        #expect(original.nets == roundtrip.nets)
        let source = try TimingCore.SPEFParser().parse(sourceBytes)
        #expect(Set(source.networks.map(\.name)) == Set(PhysicalInverterElectricalFixture.portNames))
        let caps = source.networks.flatMap(\.capacitances)
        let sourceSame = caps.filter { $0.second?.ownerNet == $0.first.ownerNet }
        let originalSame = ir.elements.filter { $0.kind == .coupling && $0.nodeA.netName == $0.nodeB?.netName }
        #expect(!sourceSame.isEmpty && sourceSame.count == originalSame.count)
        try values(sourceSame.map(\.capacitance), originalSame.map(\.value))
        #expect(sourceSame.allSatisfy { $0.first.name != $0.second?.name })
        #expect(caps.count == ir.elements.filter { $0.kind == .capacitor || $0.kind == .coupling }.count)
        let reduction = try EquipotentialTimingParasiticReducer().reduce(source)
        #expect(reduction.evidence.policyID == TimingParasiticReductionEvidence.currentPolicyID)
        #expect(!reduction.evidence.isDistributedSignoffEvidence)
        #expect(reduction.evidence.collapsedIntraNetCapacitances == sourceSame.sorted { $0.source < $1.source })
        #expect(reduction.evidence.assumptions.contains("distributed-finite-resistance-dynamics-not-evaluated"))
        #expect(reduction.effectiveLoads.values.allSatisfy { $0.isFinite && $0 > 0 })
        for name in PhysicalInverterElectricalFixture.portNames {
            let ground = ir.elements.filter { $0.kind == .capacitor && $0.nodeA.netName.value == name }.reduce(0) { $0 + $1.value }
            let incident = ir.elements.filter { element in
                element.kind == .coupling && element.nodeA.netName != element.nodeB?.netName
                    && (element.nodeA.netName.value == name || element.nodeB?.netName.value == name)
            }.reduce(0) { $0 + $1.value }
            close(try #require(reduction.effectiveLoads[name]), ground + incident)
        }
        try fixture.verifyOriginals()
        return PEXEvidence(result: result, ir: ir, canonical: canonical, source: source, reduction: reduction)
    }

    private static func operators(original: ParasiticIR, roundtrip: ParasiticIR) throws {
        func key(_ element: ParasiticElement) -> String {
            let a = "\(element.nodeA.netName.value)/\(element.nodeA.nodeName.value)"
            let b = element.nodeB.map { "\($0.netName.value)/\($0.nodeName.value)" } ?? "ground"
            return "\(element.kind.rawValue)|\(a)|\(b)"
        }
        let first = Dictionary(grouping: original.elements, by: key)
        let second = Dictionary(grouping: roundtrip.elements, by: key)
        #expect(Set(first.keys) == Set(second.keys))
        #expect(original.elements.count == roundtrip.elements.count)
        for name in first.keys {
            try values(try #require(first[name]).map(\.value), try #require(second[name]).map(\.value))
        }
        #expect(original.nets.count == roundtrip.nets.count)
        for net in original.nets {
            let parsed = try #require(roundtrip.nets.first { $0.name == net.name })
            #expect(parsed.nodes.count == net.nodes.count)
            #expect(Set(parsed.nodes.map(\.name)) == Set(net.nodes.map(\.name)))
            #expect(Set(parsed.nodes.filter { $0.kind == .pin }.map(\.name)) == Set(net.nodes.filter { $0.kind == .pin }.map(\.name)))
        }
    }

    static func sta(_ stage: FlowStageResult, pex: PEXEvidence,
        timing: PhysicalInverterTimingFixture, store: XcircuiteWorkspaceStore) async throws {
        #expect(stage.status == .succeeded, "\(stage.diagnostics)")
        #expect(stage.gates.contains { $0.gateID == "timing.sta" && $0.status == .passed })
        let result = try await load(STAExecutionResult.self, id: "timing-sta-result", stage: stage, store: store)
        #expect(result.status == .completed, "\(result.diagnostics)")
        #expect(result.payload.violations.isEmpty)
        #expect(result.payload.analyzedCorners == [timing.cornerID])
        #expect(result.payload.analyzedModes == ["sample_nominal"])
        #expect(result.evidence.provenance.producer.identifier == "timing.sta")
        let request = try await load(STARequest.self, id: "timing-sta-request", stage: stage, store: store)
        #expect(request.topDesignName == "TOP" && request.requiresPostLayoutInputs)
        #expect(request.processID == timing.processID && request.pdkVersion == timing.pdkVersion)
        #expect(request.parasitics?.reference == pex.canonical.reference)
        #expect(request.design.reference == timing.designBinding.reference)
        #expect(request.libraries.map { $0.artifact.reference } == [timing.libraryBinding.reference])
        #expect(request.pdkManifest.reference == timing.pdkBinding.reference)
        #expect(request.pdkDigest?.hexadecimalValue == timing.pdkDigest)
        #expect(request.constraints.descriptor.kind == .constraint && request.constraints.descriptor.format == .sdc)
        let constraintBindings = result.inputBindings.filter { $0.reference == request.constraints.reference }
        try #require(constraintBindings.count == 1)
        let constraintBinding = try #require(constraintBindings.first)
        let retainedConstraints = try SDCParser().parse(
            await FileSystemTimingArtifactReader(workspaceRoot: store.projectRoot).read(constraintBinding),
            modeID: "sample_nominal")
        close(retainedConstraints.defaultInputSlew, timing.inputSlew)
        #expect(retainedConstraints.defaultOutputLoad == 0)
        #expect(retainedConstraints.outputDelays.count == 1 && retainedConstraints.outputDelays[0].port == "out")
        #expect(result.inputBindings.map(\.reference) == request.inputs)
        #expect(result.evidence.provenance.inputs == request.inputs)
        #expect(result.payload.provenance.isCompleteForSTA)
        #expect(result.payload.provenance.parasiticsDigest == pex.canonical.reference.digest.hexadecimalValue)
        #expect(result.payload.provenance.libraryDigests == [timing.libraryBinding.reference.digest.hexadecimalValue])
        let selection = try #require(result.payload.processSelection)
        #expect(selection.processID == timing.processID && selection.pdkVersion == timing.pdkVersion)
        #expect(selection.manifest == timing.pdkBinding.reference)
        #expect(selection.librariesByCorner[timing.cornerID] == timing.libraryBinding.reference)
        #expect(selection.corners.first?.pvt.voltage == 3.3 && selection.corners.first?.pvt.temperatureCelsius == 27)
        let evidence = try #require(result.payload.parasiticReduction)
        #expect(evidence == pex.reduction.evidence)
        #expect(!evidence.isDistributedSignoffEvidence)
        #expect(result.diagnostics.contains { $0.code.rawValue == "timing.sta.equipotential_cap_load_approximation" })
        #expect(result.diagnostics.contains { $0.code.rawValue == "timing.sta.intra_net_dynamic_capacitance_not_evaluated" })
        let parasiticLoad = try #require(evidence.effectiveLoads["out"])
        #expect(parasiticLoad > 0)
        let totalLoad = timing.externalLoad + parasiticLoad
        // Admission belongs to the checked public characterization boundary. Native STA's
        // ordinary table lookup is compared only at this explicitly admitted point.
        try timing.checkOperatingPoint(load: totalLoad)
        let stages = result.payload.criticalPaths.flatMap(\.stages)
        #expect(!stages.isEmpty)
        for path in result.payload.criticalPaths {
            #expect(path.startpoint == "in" && path.endpoint == "out")
            #expect(path.required > path.arrival && path.slack > 0)
        }
        for actual in stages {
            #expect(actual.instance == "U1" && actual.cell == "INV" && actual.inputPin == "in")
            #expect(actual.inputNet == "in" && actual.outputNet == "out")
            #expect(actual.inputEdge != actual.outputEdge)
            close(actual.load, totalLoad)
            for table in timing.tables {
                let minimumSlew = try #require(table.inputSlews.first)
                let maximumSlew = try #require(table.inputSlews.last)
                let minimumLoad = try #require(table.outputLoads.first)
                let maximumLoad = try #require(table.outputLoads.last)
                #expect(timing.inputSlew >= minimumSlew && timing.inputSlew <= maximumSlew)
                #expect(actual.load >= minimumLoad && actual.load <= maximumLoad)
            }
            let checked = try timing.characterizedLibrary.evaluate(cell: "INV", fromPin: "in", toPin: "out",
                edge: actual.outputEdge, inputSlew: timing.inputSlew, outputLoad: actual.load)
            close(actual.delay, checked.delay)
            close(actual.outputSlew, checked.outputSlew)
            #expect(actual.delay > 0 && actual.outputSlew > 0)
            let externalOnly = try timing.characterizedLibrary.evaluate(cell: "INV", fromPin: "in", toPin: "out",
                edge: actual.outputEdge, inputSlew: timing.inputSlew, outputLoad: timing.externalLoad)
            #expect(checked.delay > externalOnly.delay)
        }
    }

    private static func values(_ first: [Double], _ second: [Double]) throws {
        #expect(first.count == second.count)
        for (a, b) in zip(first.sorted(), second.sorted()) { close(a, b) }
    }

    static func close(_ actual: Double, _ expected: Double) {
        // The genuine SPEF writer publishes 12 significant decimal digits.
        #expect(actual.isFinite && expected.isFinite)
        #expect(abs(actual - expected) <= max(abs(expected) * 1e-10, 1e-30), "\(actual) != \(expected)")
    }
}
