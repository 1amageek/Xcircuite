import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import DRCEngine
import Foundation
import LayoutCore
import LayoutIO
import LayoutVerify
import LVSEngine
import PEXCore
import PEXNative
import PEXParsers
import PhysicalDesignCore
import PhysicalInverterCharacterizationSupport
import PhysicalInverterTestSupport
import STAEngine
import Testing
import TimingCore
import ToolQualification
import Xcircuite

struct PhysicalCandidateFeedback: Sendable {
    let fixture: PhysicalCandidateFixture
    let produced: PhysicalCandidateFixture.Produced
    let configuration: NativePEXConfiguration
    let configurationArtifact: FlowArtifactBinding
    let referenceArtifact: FlowArtifactBinding
    let specs: [XcircuiteFlowStageExecutorSpec]
    let declared: [String: [XcircuiteCandidateVerificationInput]]

    static func prepare(fixture: PhysicalCandidateFixture, produced: PhysicalCandidateFixture.Produced,
        name: String) async throws -> Self {
        let bytes = try await fixture.store.verifiedData(for: produced.derived)
        let document = try MaskDataFormatConverter(tech: fixture.master.technology).importFromData(bytes, format: .gds)
        let original = try MaskDataFormatConverter(tech: fixture.master.technology).importDocument(
            from: fixture.root.appending(path: "master.gds"), format: .gds)
        let source = try #require(original.cells.first { $0.name == "INV" })
        let master = try #require(document.cells.first { $0.name == "INV" })
        #expect(master.shapes.map(\.geometry) == source.shapes.map(\.geometry))
        #expect(master.labels.map(\.text) == source.labels.map(\.text))
        let top = try #require(document.cells.first { $0.name == "TOP" })
        #expect(top.instances.count == 1 && top.instances.first?.cellID == master.id)
        let cell = try #require(produced.snapshot.cells.first { $0.id == "U1" })
        #expect(top.instances.first?.transform.translation == .init(x: Double(cell.x) / 1000, y: Double(cell.y) / 1000))
        let m1 = LayoutLayerID(name: "M1", purpose: "drawing")
        let topDefinitions = try PhysicalCandidateFixture.ports.map { name -> NativePEXPinDefinition in
            let native = try #require(produced.snapshot.pins.first { $0.cellID == nil && $0.name == name })
            let port = try #require(native.topPort)
            let pin = try #require(top.pins.first { $0.name == name })
            let scale = document.units.scale
            func midpoint(placement: Int64, origin: Int64, span: Int64) throws -> Int64 {
                let (minimum, minimumOverflow) = placement.addingReportingOverflow(origin)
                try #require(!minimumOverflow)
                let (maximum, maximumOverflow) = minimum.addingReportingOverflow(span)
                try #require(!maximumOverflow && span > 0)
                let (doubledCenter, centerOverflow) = minimum.addingReportingOverflow(maximum)
                try #require(!centerOverflow && doubledCenter.isMultiple(of: 2))
                return doubledCenter / 2
            }
            // Source endpoints own the exact integer center before one DBU conversion.
            let centerX = try midpoint(placement: port.placementX, origin: port.rectangle.x, span: port.rectangle.width)
            let centerY = try midpoint(placement: port.placementY, origin: port.rectangle.y, span: port.rectangle.height)
            let x = scale.micrometers(forDatabaseUnits: centerX)
            let y = scale.micrometers(forDatabaseUnits: centerY)
            let width = scale.micrometers(forDatabaseUnits: port.rectangle.width)
            let height = scale.micrometers(forDatabaseUnits: port.rectangle.height)
            #expect(pin.layer == m1 && pin.position == .init(x: x, y: y))
            #expect(pin.size == .init(width: width, height: height))
            #expect(pin.netID != nil)
            return .init(cellName: "TOP", pin: pin)
        }
        #expect(Set(top.pins.map(\.name)) == Set(PhysicalCandidateFixture.ports) && top.pins.count == 4)
        let limits = NativePEXCaptureLimits()
        let capture = try DeviceExtractor().captureConductors(document: document, tech: fixture.master.technology,
            cellID: top.id, limits: limits.geometryLimits, electricalContext: .deviceAwareMOS)
        #expect(capture.hierarchy.units == document.units)
        let units = capture.coordinateUnits
        func exact(_ micrometers: Double) throws -> Int32 {
            let value = try units.scale.databaseUnits(forMicrometers: micrometers)
            let restored = units.scale.micrometers(forDatabaseUnits: value)
            try #require(abs(restored - micrometers) <= max(restored.ulp, micrometers.ulp) * 4)
            return try #require(Int32(exactly: value))
        }
        let netBindings = try topDefinitions.map { definition -> NativePEXInputNetBinding in
            let index = try #require(capture.pins.first { capture.hierarchy.pins[$0.sourcePinIndex].name == definition.pin.name && $0.occurrenceIndex == 0 })
            let declared = try #require(index.declaredNet)
            try #require(capture.hierarchy.occurrences.indices.contains(declared.occurrenceIndex))
            let occurrence = capture.hierarchy.occurrences[declared.occurrenceIndex]
            let owners = document.cells.filter { $0.id == occurrence.sourceCellID }
            try #require(owners.count == 1)
            let owner = try #require(owners.first)
            let sourceNets = owner.nets.filter { $0.id == declared.netID }
            try #require(sourceNets.count == 1)
            let sourceNet = try #require(sourceNets.first)
            return .init(selector: .sourceDeclared(occurrenceIndex: declared.occurrenceIndex,
                expectedCellName: owner.name, sourceNetName: sourceNet.name), netName: .init(definition.pin.name))
        }
        let electrodes = try topDefinitions.map { definition -> NativePEXElectrodeBinding in
            let pinIndex = try #require(capture.pins.firstIndex { capture.hierarchy.pins[$0.sourcePinIndex].name == definition.pin.name && $0.occurrenceIndex == 0 })
            let box = LayoutRect(origin: .init(x: definition.pin.position.x - definition.pin.size.width / 2,
                y: definition.pin.position.y - definition.pin.size.height / 2), size: definition.pin.size)
            let left = definition.pin.name != "out"
            return .init(pinIndex: pinIndex,
                terminal: .init(netName: .init(definition.pin.name), nodeName: .init(definition.pin.name)),
                faces: [.init(side: left ? .minX : .maxX, coordinate: try exact(left ? box.minX : box.maxX),
                    begin: try exact(box.minY), end: try exact(box.maxY))])
        }
        let configuration = try NativePEXConfiguration(version: 3, layoutTechnology: fixture.master.technology,
            layers: ["ACTIVE", "POLY", "CONTACT", "M1", "VIA1", "M2"].map { layer in
                .init(layerID: .init(name: layer, purpose: layer == "CONTACT" || layer == "VIA1" ? "cut" : "drawing"),
                    electricalName: layer, isConductive: layer != "CONTACT" && layer != "VIA1")
            }, supplementalPins: [], netBindings: netBindings, electrodeBindings: electrodes,
            expectedCoordinateUnits: units, maximumCellSpanDatabaseUnits: exact(0.2), captureLimits: limits, electricalContext: .deviceAwareMOS)
        let prepared = try LayoutPEXInputPreparer().prepare(document: document, topCell: "TOP", configuration: configuration)
        #expect(prepared.snapshot.coordinateUnits == units && prepared.snapshot.electricalContext == .deviceAwareMOS)
        #expect(prepared.snapshot.hierarchy.pins == capture.hierarchy.pins)
        #expect(prepared.snapshot.pins == capture.pins)
        #expect(prepared.netBindings.count == 4)
        try #require(prepared.netBindings.count == netBindings.count)
        for (index, binding) in prepared.netBindings.enumerated() {
            #expect(binding.netName == netBindings[index].netName)
            let pin = try #require(capture.pins.first { capture.hierarchy.pins[$0.sourcePinIndex].name == binding.netName.value && $0.occurrenceIndex == 0 })
            #expect(pin.declaredNet == .init(occurrenceIndex: binding.occurrenceIndex, netID: binding.netID))
        }
        #expect(prepared.snapshot.components.count == 4)
        #expect(prepared.snapshot.opens.isEmpty && prepared.snapshot.shortComponentIndices.isEmpty)
        let topPins = prepared.snapshot.pins.filter { $0.occurrenceIndex == 0 }
        #expect(Set(topPins.map { prepared.snapshot.hierarchy.pins[$0.sourcePinIndex].name }) == Set(PhysicalCandidateFixture.ports))
        #expect(topPins.count == 4)
        for pin in topPins { #expect(pin.componentIndices.count == 1 && !pin.footprintIndices.isEmpty) }
        let devices = try DeviceExtractor().extract(document: document, tech: fixture.master.technology)
        #expect(devices.netlist.devices.count == 2)
        #expect(devices.netlist.devices.filter { $0.kind == .nmos }.count == 1)
        #expect(devices.netlist.devices.filter { $0.kind == .pmos }.count == 1)
        for device in devices.netlist.devices {
            #expect(abs(device.parameters.width - 2) < 1e-12 && abs(device.parameters.length - 0.18) < 1e-12)
            #expect(device.parameters.multiplier == 1)
        }
        let config = try await fixture.store.persistProjectArtifact(content: PhysicalInverterCharacterizationFixture.encode(configuration),
            logicalID: name + "-native-configuration", relativePath: ArtifactRelativePath(segments: [name + "-native-configuration.json"]),
            descriptor: .init(role: .input, kind: ArtifactKind(rawValue: PEXArtifactKind.nativeConfigurationInput.foundationRawValue), format: .json), mode: .immutable)
        let reference = try PEXNativeInputReference(configurationURL: fixture.root.appending(path: config.path),
            calibrations: [.init(artifactID: fixture.calibration.reference.id, url: fixture.root.appending(path: fixture.calibration.path))])
        let referenceBinding = try await fixture.store.persistProjectArtifact(content: PhysicalInverterCharacterizationFixture.encode(reference),
            logicalID: name + "-native-reference", relativePath: ArtifactRelativePath(segments: [name + "-native-reference.json"]),
            descriptor: .init(role: .input, kind: .other, format: .json), mode: .immutable)
        let technology = try fixture.binding("technology")
        let schematic = try fixture.binding("top-spice")
        let profile = try fixture.binding("profile"), deck = try fixture.binding("deck")
        let specs: [XcircuiteFlowStageExecutorSpec] = [
            .physicalReview(.init(manifestInput: .artifact(produced.manifest))),
            .pex(.init(stageID: "pex.extract", layoutInput: .artifact(produced.derived), layoutFormat: .gds,
                sourceNetlistInput: .artifact(schematic), topCell: "TOP", corners: [fixture.law.corner],
                technology: .input(.artifact(fixture.electricalTechnology)),
                nativeInput: .init(referenceInput: .artifact(referenceBinding), configurationInput: .artifact(config)),
                backendSelection: .init(backendID: "native"), options: .default, staSPEFCornerID: fixture.law.cornerID)),
            .timingSTA(.init(inputs: fixture.timing.inputs)),
            .nativeDRC(.init(stageID: "drc.native", layoutInput: .artifact(produced.derived), layoutFormat: .gds,
                topCell: "TOP", technologyInput: .artifact(technology),
                options: .init(requireAntennaRules: true, electricalContext: .deviceAwareMOS))),
            .nativeLVS(.init(stageID: "signoff.lvs", layoutGDSInput: .artifact(produced.derived), layoutFormat: .gds,
                schematicNetlistInput: .artifact(schematic), topCell: "TOP", technologyInput: .artifact(technology),
                extractionProfileInput: .artifact(profile), extractionDeckInput: .artifact(deck), processProfileID: fixture.profileID))
        ]
        let codec = PhysicalDesignJSONCodec()
        let manifest = try codec.decode(PhysicalDesignRunManifest.self, from: await fixture.store.verifiedData(for: produced.manifest))
        let sourceArtifacts = try await fixture.store.loadRunManifest(runID: produced.runID).artifacts
        let review = try manifest.artifacts.map { domain in
            try #require(sourceArtifacts.first { $0.reference == domain.reference })
        }
        let declarations: [String: [XcircuiteCandidateVerificationInput]] = [
            "physical.review": ([produced.manifest] + review).map { .artifact($0) },
            "pex.extract": [produced.derived, schematic, referenceBinding, config, fixture.calibration, fixture.electricalTechnology].map { .artifact($0) },
            "timing.sta": [.artifact(fixture.timing.design), .artifact(fixture.timing.library), .artifact(fixture.timing.constraints),
                .artifact(fixture.timing.pdk), .stageArtifact(.init(stageID: "pex.extract", artifactID: "sta-spef-roundtrip-fixture_nominal", kind: .parasitics, format: .spef))],
            "drc.native": [produced.derived, technology].map { .artifact($0) },
            "signoff.lvs": [schematic, produced.derived, technology, profile, deck].map { .artifact($0) }
        ]
        return Self(fixture: fixture, produced: produced, configuration: configuration,
            configurationArtifact: config, referenceArtifact: referenceBinding, specs: specs, declared: declarations)
    }

    func registry() throws -> XcircuiteOperationRegistry {
        let source: XcircuiteFlowStageExecutorSpec = .physicalDesign(.init(stageID: "physical.global-route",
            requestInput: .artifact(produced.request), allowedStages: [.globalRouting]))
        return try XcircuiteOperationRegistry(stageRegistrations: specs.map { .init(spec: $0) },
            stageThenImportRegistrations: XcircuiteStageImportRegistrations.make(executors: [source], inputReader: fixture.store))
    }

    func dispatchRequest(execution: XcircuiteCandidateMutationExecution,
        artifacts: XcircuiteCandidateMutationExecutionArtifacts, stages: [FlowStageDefinition]
    ) async throws -> XcircuiteVerificationDispatchRequest {
        var inputs: [XcircuiteCandidateVerificationStageInput] = []
        for requirement in execution.commitExecution.verificationRequirements where requirement.kind == .flowStage {
            let stageID = try #require(requirement.stageID)
            inputs.append(try await XcircuiteCandidateVerificationStageInputBuilder(persistence: fixture.store).build(
                commitExecution: execution.commitExecution, commitExecutionArtifact: artifacts.commitExecution,
                requirement: requirement, inputs: try #require(declared[stageID]), maximumArtifactByteCount: 32 * 1_024 * 1_024))
        }
        let ordered = try stages.map { stage in try #require(inputs.first { $0.stageID == stage.stageID }) }
        let flow = FlowOperationRequest(workspaceID: try FlowWorkspaceID(rawValue: await fixture.store.loadManifest().identity.projectID),
            runID: execution.commitExecution.runID, intent: "Verify the exact full-mask physical candidate with actual engines",
            stages: stages,
            stageInputs: ordered.map(\.flowStageInputBinding), allowExistingRun: true)
        return .init(commitExecution: execution.commitExecution, commitExecutionArtifact: artifacts.commitExecution,
            stageInputs: ordered, flowRequest: flow, maximumArtifactByteCount: 32 * 1_024 * 1_024)
    }

    func verify(execution: XcircuiteCandidateMutationExecution, artifacts: XcircuiteCandidateMutationExecutionArtifacts,
        registry: XcircuiteOperationRegistry) async throws -> (XcircuiteVerificationDispatchResult, FlowArtifactBinding) {
        let request = try await dispatchRequest(execution: execution, artifacts: artifacts,
            stages: specs.map { .init(stageID: $0.stageID, displayName: $0.stageID) })
        let runtime = try XcircuiteFlowRuntime(toolRegistry: ToolRegistry(), healthResults: [:],
            executors: specs.map { try XcircuiteFlowStageRegistration(spec: $0).makeExecutor(projectRoot: fixture.root) }, operationRegistry: registry, workspaceStore: fixture.store)
        let dispatch = try await XcircuiteVerificationDispatcher(runner: runtime, artifactReader: fixture.store).dispatch(request)
        #expect(dispatch.flowResult.stages.map(\.stageID) == specs.map(\.stageID))
        #expect(dispatch.evidenceBinding.stageEvidence.count == 5)
        let binding = try await XcircuiteVerificationEvidenceStore(workspaceStore: fixture.store).persist(
            dispatch.evidenceBinding, commitExecutionArtifact: artifacts.commitExecution)
        try await inspect(dispatch.flowResult)
        return (dispatch, binding)
    }

    func inspect(_ flow: FlowRunResult) async throws {
        func value<T: Decodable>(_ type: T.Type, stage: String, id: String) async throws -> T {
            let result = try #require(flow.stages.first { $0.stageID == stage })
            let binding = try #require(result.artifacts.first { $0.logicalID == id })
            return try JSONDecoder().decode(type, from: await fixture.store.verifiedData(for: binding))
        }
        let pexStage = try #require(flow.stages.first { $0.stageID == "pex.extract" })
        let pex = try await value(PEXRunResult.self, stage: "pex.extract", id: "pex-run-result")
        #expect(pex.status == .success && pex.provenance.producer.identifier == "pex-native")
        #expect(pex.artifactManifest.backendExecutions.first?.invocation.mode == .inProcess)
        let request = try await value(PEXRunRequest.self, stage: "pex.extract", id: "pex-request")
        #expect(request.executionInputArtifacts.contains(produced.derived.reference))
        #expect(request.options.sourceConnectivityPolicy == .warn)
        #expect(request.nativeInput?.calibrations.map(\.artifactID) == [fixture.calibration.reference.id])
        let capturedConfig = try #require(pexStage.artifacts.first { $0.logicalID == "pex-native-configuration-input" })
        #expect(try JSONDecoder().decode(NativePEXConfiguration.self,
            from: await fixture.store.verifiedData(for: capturedConfig)) == configuration)
        let capturedCalibration = try #require(pexStage.artifacts.first { $0.reference.id == fixture.calibration.reference.id })
        #expect(try await fixture.store.verifiedData(for: capturedCalibration)
            == (try await fixture.store.verifiedData(for: fixture.calibration)))
        #expect(pex.artifactManifest.artifacts(kind: .calibrationInput).contains { $0.availability == .available })
        #expect(pex.artifactManifest.artifacts(kind: .nativeConfigurationInput).contains { $0.availability == .available })
        let checkerRecord = try #require(pex.artifactManifest.artifacts(kind: .sourceConnectivityReport).first)
        let checkerBinding = try #require(pexStage.artifacts.first { $0.logicalID == checkerRecord.id.rawValue })
        let checker = try JSONDecoder().decode(PEXSourceConnectivityReport.self, from: await fixture.store.verifiedData(for: checkerBinding))
        #expect(request.topCell == "TOP" && request.sourceNetlistFormat == .spice)
        #expect(request.executionInputArtifacts.contains(try fixture.binding("top-spice").reference))
        #expect(checker.status == .passed && checker.sourceNetlistFormat == .spice)
        // TOP and its single INV occurrence each declare the original four terminals.
        #expect(checker.sourceNodeCount == PhysicalCandidateFixture.ports.count * 2)
        #expect(checker.extractedPinNodeCount == PhysicalCandidateFixture.ports.count)
        #expect(checker.matchedPinNodeCount == PhysicalCandidateFixture.ports.count)
        #expect(checker.unmatchedExtractedPinNodes.isEmpty && checker.sourceOnlyNodes.isEmpty && checker.diagnostics.isEmpty)
        #expect(!pex.warnings.contains { $0.message.hasPrefix("Source-netlist connectivity:") })
        let ir = try #require(pex.cornerResults.first?.ir)
        #expect(Set(ir.nets.map { $0.name.value }) == Set(PhysicalCandidateFixture.ports))
        for net in ir.nets { #expect(net.nodes.filter { $0.kind == .pin }.map { $0.name.value } == [net.name.value]) }
        #expect(ir.elements.contains { $0.kind == .capacitor })
        #expect(ir.elements.allSatisfy { $0.value.isFinite && $0.value > 0 })
        #expect(ir.elements.contains { $0.kind == .coupling && $0.nodeA.netName == $0.nodeB?.netName })
        #expect(ir.elements.contains { $0.kind == .coupling && $0.nodeA.netName != $0.nodeB?.netName })
        let raw = try #require(pexStage.artifacts.first { $0.logicalID == "spef-roundtrip-fixture_nominal" })
        let alias = try #require(pexStage.artifacts.first { $0.logicalID == "canonical-spef-roundtrip-fixture_nominal" })
        let canonical = try #require(pexStage.artifacts.first { $0.logicalID == "sta-spef-roundtrip-fixture_nominal" })
        #expect(raw.reference.id == alias.reference.id && raw.reference.id != canonical.reference.id)
        let originalBytes = try await fixture.store.verifiedData(for: raw)
        #expect(originalBytes == (try await fixture.store.verifiedData(for: alias)))
        let bytes = try await fixture.store.verifiedData(for: canonical)
        let technology = try fixture.law.technology(calibration: fixture.calibration.reference.id)
        let roundtrip = try SPEFPEXParser().parse(.init(format: .spef, fileURLs: [fixture.root.appending(path: canonical.path)]),
            context: .init(cornerID: fixture.law.cornerID, runID: pex.runID, topCell: "TOP", technology: technology, options: .default))
        let original = try SPEFPEXParser().parse(.init(format: .spef, fileURLs: [fixture.root.appending(path: raw.path)]),
            context: .init(cornerID: fixture.law.cornerID, runID: pex.runID, topCell: "TOP", technology: technology, options: .default))
        #expect(original.nets == roundtrip.nets)
        #expect(original.elements == roundtrip.elements)
        #expect(ir.nets.count == roundtrip.nets.count)
        for net in ir.nets {
            let parsed = try #require(roundtrip.nets.first { $0.name == net.name })
            #expect(parsed.nodes.count == net.nodes.count)
            #expect(Set(parsed.nodes.map(\.name)) == Set(net.nodes.map(\.name)))
            #expect(parsed.nodes.filter { $0.kind == .pin }.map { $0.name.value } == [net.name.value])
        }
        func operators(_ source: ParasiticIR) -> [String: [Double]] {
            Dictionary(grouping: source.elements) { element in
                "\(element.kind.rawValue)|\(element.nodeA.netName.value)/\(element.nodeA.nodeName.value)|\(element.nodeB.map { "\($0.netName.value)/\($0.nodeName.value)" } ?? "ground")"
            }.mapValues { $0.map(\.value).sorted() }
        }
        let first = operators(ir), second = operators(roundtrip)
        #expect(first.keys.sorted() == second.keys.sorted() && ir.elements.count == roundtrip.elements.count)
        for key in first.keys {
            let a = try #require(first[key]), b = try #require(second[key])
            #expect(a.count == b.count)
            for (left, right) in zip(a, b) { close(left, right) }
        }
        let source = try TimingCore.SPEFParser().parse(bytes)
        let reduction = try EquipotentialTimingParasiticReducer().reduce(source)
        let intra = source.networks.flatMap(\.capacitances).filter { $0.second?.ownerNet == $0.first.ownerNet }
        #expect(!intra.isEmpty && reduction.evidence.collapsedIntraNetCapacitances.count == intra.count)
        #expect(!reduction.evidence.isDistributedSignoffEvidence)
        let load = PhysicalCandidateTiming.externalLoad + (try #require(reduction.effectiveLoads["out"]))
        try fixture.timing.check(load: load)
        let sta = try await value(STAExecutionResult.self, stage: "timing.sta", id: "timing-sta-result")
        let staRequest = try await value(STARequest.self, stage: "timing.sta", id: "timing-sta-request")
        #expect(staRequest.parasitics?.reference == canonical.reference)
        #expect(sta.status == .completed && sta.payload.violations.isEmpty)
        #expect(sta.payload.parasiticReduction == reduction.evidence)
        #expect(sta.diagnostics.contains { $0.code.rawValue == "timing.sta.intra_net_dynamic_capacitance_not_evaluated" })
        let pathStages = sta.payload.criticalPaths.flatMap(\.stages)
        #expect(!pathStages.isEmpty)
        for actual in pathStages {
            #expect(actual.instance == "U1" && actual.cell == "INV" && actual.inputNet == "in" && actual.outputNet == "out")
            close(actual.load, load)
            let expected = try fixture.timing.characterized.evaluate(cell: "INV", fromPin: "in", toPin: "out",
                edge: actual.outputEdge, inputSlew: fixture.timing.slew, outputLoad: actual.load)
            close(actual.delay, expected.delay)
            close(actual.outputSlew, expected.outputSlew)
        }
        let drc = try await value(DRCExecutionResult.self, stage: "drc.native", id: "drc-execution-result")
        #expect(drc.result.completed && drc.result.success && drc.result.passed)
        #expect(drc.result.diagnostics.isEmpty)
        #expect(drc.result.backendID == "native-gds" && drc.provenance.invocation?.mode == .inProcess)
        #expect(drc.request.options.electricalContext == .deviceAwareMOS)
        #expect(drc.request.waiverURL == nil && drc.waiverReport == nil)
        let drcLog = try String(contentsOf: URL(filePath: drc.result.logPath), encoding: .utf8)
        #expect(drcLog.components(separatedBy: "\n").first == "0 violation(s) on TOP", "\(drcLog)")
        #expect(drc.request.executionInputArtifacts.contains(produced.derived.reference))
        let lvs = try await value(LVSExecutionResult.self, stage: "signoff.lvs", id: "lvs-execution-result")
        #expect(lvs.result.passed && lvs.request.executionInputArtifacts.contains { $0.id == produced.derived.reference.id })
        for stage in flow.stages {
            #expect(stage.status == .succeeded && !stage.gates.contains { $0.status == .failed })
            for artifact in stage.artifacts { _ = try await fixture.store.verifiedData(for: artifact) }
        }
        try fixture.originals()
    }

    private func close(_ left: Double, _ right: Double) {
        #expect(abs(left - right) <= max(abs(left), abs(right)) * 1e-8 + 1e-25)
    }
}
