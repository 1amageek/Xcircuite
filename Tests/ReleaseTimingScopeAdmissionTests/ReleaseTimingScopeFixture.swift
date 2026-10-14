import CircuiteFoundation
import CircuiteFoundationCrypto
import CircuiteFoundationFoundation
import DesignFlowKernel
import Foundation
import LogicIR
import LogicDesignSerialization
import PDKCore
import ReleaseCore
import SignalIntegrityEngine
import SignoffEngine
import STAEngine
import Testing
import TimingCore
import ToolQualification
@testable import Xcircuite

struct ReleaseTimingScopeFixture {
    let root: URL
    let store: XcircuiteWorkspaceStore
    let stage: FlowStageResult
    let actualReduction: TimingParasiticReductionEvidence
    let qualification: ToolProcessQualificationEvidence
    let assemblyRequest: ReleaseSignoffEvidenceAssemblyRequest
    let evaluatedAt: Date

    static func make(
        analysis: ReleaseTimingScopeAdmissionTests.Analysis,
        retainedReduction: ReleaseTimingScopeAdmissionTests.RetainedReduction,
        externalProducer: Bool = false, failedResult: Bool = false
    ) async throws -> Self {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "release-timing-scope-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        do {
            return try await build(root: root, analysis: analysis, retainedReduction: retainedReduction,
                externalProducer: externalProducer, failedResult: failedResult)
        } catch {
            try FileManager.default.removeItem(at: root)
            throw error
        }
    }

    private static func build(
        root: URL, analysis: ReleaseTimingScopeAdmissionTests.Analysis,
        retainedReduction: ReleaseTimingScopeAdmissionTests.RetainedReduction,
        externalProducer: Bool, failedResult: Bool
    ) async throws -> Self {
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "timing-scope"
        let createdAt = Date()
        let run = try FlowRunManifest(runID: runID, status: .created,
            actor: FlowRunActor(kind: .system, identifier: "scope-test"),
            createdAt: createdAt, updatedAt: createdAt)
        _ = try await store.saveRunLedger(FlowRunLedger(runID: runID, runManifest: run, stages: []))
        let manifest = try await store.loadManifest()
        let context = FlowExecutionContext(
            workspaceID: try FlowWorkspaceID(rawValue: manifest.identity.projectID), runID: runID,
            infrastructure: store, toolRegistry: ToolRegistry(), healthResults: [:])
        try writeInputs(root: root, hasLoss: retainedReduction != .empty)
        let pdkData = try Data(contentsOf: root.appending(path: "pdk.json"))
        let pdkDigest = try SHA256ContentDigester().digest(data: pdkData, using: .sha256)
        let rawStore = try FileSystemTimingArtifactStore(
            workspaceRoot: root, outputDirectory: root.appending(path: "native"))
        let reader = FileSystemTimingArtifactReader(workspaceRoot: root)
        let stage: FlowStageResult
        let sourceProducer: ReleaseSignoffEvidenceProducer
        let axis: ReleaseSignoffAxis
        switch analysis {
        case .sta:
            let executor = TimingSTAFlowStageExecutor(inputs: TimingSTAFlowInputs(
                design: .path("design.json"), libraries: [.init(input: .path("library.lib"), cornerIDs: ["typical"])],
                constraints: .path("constraints.sdc"), pdkManifest: .path("pdk.json"),
                parasitics: .path("input.spef"), topDesignName: "top", processID: "scope-process",
                pdkVersion: "1", pdkDigest: pdkDigest.hexadecimalValue,
                modeIDs: ["functional"], cornerIDs: ["typical"], requiresPostLayoutInputs: true),
                engine: NativeSTAEngine(reader: reader, artifactStore: rawStore))
            stage = try await executor.execute(stage: .init(stageID: executor.stageID, displayName: "STA"), context: context)
            sourceProducer = .staticTiming
            axis = .timing
        case .signalIntegrity:
            let executor = TimingSIFlowStageExecutor(inputs: TimingSIFlowInputs(
                design: .path("design.json"), constraints: .path("constraints.sdc"),
                pdkManifest: .path("pdk.json"), parasitics: .path("input.spef"),
                topDesignName: "top", processID: "scope-process", pdkVersion: "1",
                pdkDigest: pdkDigest.hexadecimalValue, modeIDs: ["functional"]),
                engine: NativeSignalIntegrityEngine(reader: reader, artifactStore: rawStore))
            stage = try await executor.execute(stage: .init(stageID: executor.stageID, displayName: "SI"), context: context)
            sourceProducer = .signalIntegrity
            axis = .crosstalkNoise
        }
        #expect(stage.status == .succeeded, "\(stage.diagnostics)")
        let requestArtifact = try #require(stage.artifacts.first { $0.kind == .request })
        let originalResult = try #require(stage.artifacts.last { $0.kind == .report })
        let requestData = try await store.loadArtifactContent(for: requestArtifact)
        let resultData = try await store.loadArtifactContent(for: originalResult)
        let inputs: [TimingArtifactBinding]
        let raw: [TimingArtifactBinding]
        let provenance: ExecutionProvenance
        let reduction: TimingParasiticReductionEvidence
        let retainedResultData: Data
        switch analysis {
        case .sta:
            let request = try JSONDecoder().decode(STARequest.self, from: requestData)
            let result = try JSONDecoder().decode(STAExecutionResult.self, from: resultData)
            #expect(result.status == .completed)
            #expect(result.payload.violations.isEmpty)
            #expect(result.payload.analyzedCorners == request.requestedCornerIDs)
            #expect(result.payload.analyzedModes == request.requestedModeIDs)
            #expect(result.payload.provenance.isCompleteForSTA)
            inputs = request.artifactBindings; raw = result.artifactBindings
            provenance = try retainedProvenance(result.evidence.provenance, externalProducer: externalProducer)
            reduction = try #require(result.payload.parasiticReduction)
            var payload = result.payload
            if retainedReduction == .omitted { payload.parasiticReduction = nil }
            retainedResultData = try JSONEncoder().encode(STAExecutionResult(
                runID: result.runID, status: failedResult ? .failed : result.status, payload: payload,
                inputBindings: result.inputBindings, artifactBindings: raw,
                diagnostics: result.diagnostics, provenance: provenance))
            #expect(try JSONDecoder().decode(STAExecutionResult.self, from: retainedResultData).status
                == (failedResult ? .failed : .completed))
        case .signalIntegrity:
            let request = try JSONDecoder().decode(SignalIntegrityRequest.self, from: requestData)
            let result = try JSONDecoder().decode(SignalIntegrityExecutionResult.self, from: resultData)
            #expect(result.status == .completed)
            #expect(result.payload.violations.isEmpty)
            #expect(result.payload.violationCount == 0)
            #expect(result.payload.analyzedModes == request.requestedModeIDs)
            #expect(result.payload.provenance.isCompleteForSignalIntegrity)
            inputs = request.artifactBindings; raw = result.artifactBindings
            provenance = try retainedProvenance(result.evidence.provenance, externalProducer: externalProducer)
            reduction = try #require(result.payload.parasiticReduction)
            var payload = result.payload
            if retainedReduction == .omitted { payload.parasiticReduction = nil }
            if retainedReduction == .omitted && !failedResult {
                try expectMissingSIReductionRefusal {
                    _ = try SignalIntegrityExecutionResult(runID: result.runID, status: result.status,
                        payload: payload, inputBindings: result.inputBindings, artifactBindings: raw,
                        diagnostics: result.diagnostics, provenance: provenance)
                }
                let legal = try SignalIntegrityExecutionResult(runID: result.runID, status: result.status,
                    payload: result.payload, inputBindings: result.inputBindings, artifactBindings: raw,
                    diagnostics: result.diagnostics, provenance: provenance)
                var wire = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(legal)) as? [String: Any])
                var wirePayload = try #require(wire["payload"] as? [String: Any])
                wirePayload.removeValue(forKey: "parasiticReduction")
                wire["payload"] = wirePayload
                retainedResultData = try JSONSerialization.data(withJSONObject: wire, options: [.sortedKeys])
                try expectMissingSIReductionRefusal {
                    _ = try JSONDecoder().decode(SignalIntegrityExecutionResult.self, from: retainedResultData)
                }
            } else {
                retainedResultData = try JSONEncoder().encode(SignalIntegrityExecutionResult(
                    runID: result.runID, status: failedResult ? .failed : result.status, payload: payload,
                    inputBindings: result.inputBindings, artifactBindings: raw,
                    diagnostics: result.diagnostics, provenance: provenance))
                #expect(try JSONDecoder().decode(SignalIntegrityExecutionResult.self, from: retainedResultData).status
                    == (failedResult ? .failed : .completed))
            }
        }
        let executionInputs = try inputs.enumerated().map {
            try $0.element.flowArtifactBinding(logicalID: "execution-input-\($0.offset)", producer: nil)
        }
        let rawEvidence = try raw.enumerated().map {
            try $0.element.flowArtifactBinding(logicalID: "raw-output-\($0.offset)", producer: provenance.producer)
        }
        #expect(!rawEvidence.isEmpty)
        let design = try #require(executionInputs.first { $0.kind == .netlist })
        let pdk = try #require(executionInputs.first { $0.reference.digest == pdkDigest })
        let resultArtifact = try write(retainedResultData, name: "retained-result", role: .output,
            kind: .report, root: root, producer: provenance.producer)
        let evaluatedAt = Date().addingTimeInterval(2)
        let qualified = try await qualify(provenance: provenance, inputs: executionInputs,
            rawEvidence: rawEvidence, pdk: pdk, root: root, store: store, evaluatedAt: evaluatedAt)
        let source = ReleaseSignoffEvidenceSource(axis: axis, producer: sourceProducer,
            requestArtifact: requestArtifact, resultArtifact: resultArtifact,
            executionInputs: executionInputs, rawEvidence: rawEvidence,
            qualificationEvidence: qualified.bindings, qualificationArtifact: qualified.artifact)
        return Self(root: root, store: store, stage: stage, actualReduction: reduction,
            qualification: qualified.evidence, assemblyRequest: .init(runID: runID,
                designArtifact: design, pdkArtifact: pdk, sources: [source], evaluatedAt: evaluatedAt),
            evaluatedAt: evaluatedAt)
    }

    func signoff(records: [ReleaseSignoffEvidenceReference]) async throws -> SignoffResult {
        let record = try #require(records.first)
        let profile = ScopeProfile(axis: record.axis)
        let bindings = try assemblyRequest.sources[0].allArtifacts.map { try $0.releaseBinding() }
        let request = SignoffRequest(runID: assemblyRequest.runID, inputBindings: bindings,
            profileID: "scope-boundary", designDigest: record.designDigest,
            designProvenance: LogicDesignProvenance(sourceDesignDigest: record.designDigest,
                inputDesignDigest: record.designDigest, producerID: "scope-fixture", producerVersion: "1",
                runID: assemblyRequest.runID), pdkDigest: record.pdkDigest,
            evidenceBindings: [try assemblyRequest.sources[0].resultArtifact.releaseBinding()],
            evidenceRecords: records, waivers: [SignoffWaiver(waiverID: "scope-waiver", axis: record.axis,
                reason: "Attempt to waive the complete exact scope-bound record", authority: "reviewer",
                approvedAt: evaluatedAt.addingTimeInterval(-1), expiresAt: evaluatedAt.addingTimeInterval(60),
                affectedEvidenceIDs: [record.evidenceID], designDigest: record.designDigest,
                pdkDigest: record.pdkDigest, toolID: record.toolID, toolDigest: record.toolBinaryDigest)],
            projectRoot: root.path, finalLayoutDigest: record.designDigest,
            bundleOutput: .init(rootID: try ArtifactRootID(rawValue: "xcircuite-project"),
                relativePath: try ArtifactRelativePath(segments: ["bundle.json"]),
                descriptor: .init(role: .output, kind: .release, format: .json)))
        let evaluationTime = evaluatedAt
        return try await DefaultSignoffEvaluator(profileProvider: profile, now: { evaluationTime }).execute(request)
    }

    func remove() {
        do { try FileManager.default.removeItem(at: root) }
        catch { Issue.record("Scope fixture cleanup failed: \(error)") }
    }

    static let missingSIReductionReason = "Completed signal-integrity result lacks exact settings/process/coverage observations"

    static func isMissingSIReductionRefusal(_ error: any Error) -> Bool {
        guard let timing = error as? TimingError,
              case .invariantViolation(let reason) = timing else { return false }
        return reason == missingSIReductionReason
    }

    private static func expectMissingSIReductionRefusal(_ operation: () throws -> Void) throws {
        do {
            try operation()
            Issue.record("Malformed completed SI without reduction was accepted.")
        } catch {
            #expect(isMissingSIReductionRefusal(error))
        }
    }

    private static func retainedProvenance(
        _ original: ExecutionProvenance, externalProducer: Bool
    ) throws -> ExecutionProvenance {
        guard externalProducer else { return original }
        // Re-envelop actual numerical output only to challenge release scope dispatch.
        return try ExecutionProvenance(producer: ProducerIdentity(kind: .engine,
            identifier: "scope-fixture.external", version: original.producer.version,
            build: original.producer.build), inputs: original.inputs,
            invocation: original.invocation, environment: original.environment,
            startedAt: original.startedAt, completedAt: original.completedAt)
    }

    private struct ScopeProfile: SignoffProfileProviding {
        let axis: ReleaseSignoffAxis
        func profile(profileID: String) -> ReleaseSignoffProfile? {
            ReleaseSignoffProfile(profileID: profileID, designKind: .digital,
                requirements: ReleaseSignoffAxis.allCases.map {
                    .init(axis: $0, required: $0 == axis, minimumEvidenceCount: $0 == axis ? 1 : 0)
                })
        }
    }

    private struct RetainedReader: ToolQualificationArtifactReading {
        let store: XcircuiteWorkspaceStore
        let bindings: [FlowArtifactBinding]
        func verifiedData(for reference: ArtifactReference) async throws -> Data {
            let binding = try #require(bindings.first { $0.reference == reference })
            return try await store.loadArtifactContent(for: binding)
        }
    }

    private static func write(
        _ data: Data, name: String, role: ArtifactRole = .input, kind: ArtifactKind = .evidence,
        root: URL, producer: ProducerIdentity? = nil, format: ArtifactFormat = .json
    ) throws -> FlowArtifactBinding {
        let path = try ArtifactRelativePath(segments: ["qualification", name + "." + format.rawValue])
        let url = root.appending(path: path.stringValue)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        let reference = try ArtifactReference(digest: SHA256ContentDigester().digest(data: data, using: .sha256),
            byteCount: UInt64(data.count), descriptor: .init(role: role, kind: kind, format: format))
        return try FlowArtifactBinding(logicalID: name, reference: reference,
            availability: .local(artifactID: reference.id, rootID: ArtifactRootID(rawValue: "xcircuite-project"),
                relativePath: path), producer: producer)
    }

    private static func qualify(
        provenance: ExecutionProvenance, inputs: [FlowArtifactBinding], rawEvidence: [FlowArtifactBinding],
        pdk: FlowArtifactBinding, root: URL, store: XcircuiteWorkspaceStore, evaluatedAt: Date
    ) async throws -> (evidence: ToolProcessQualificationEvidence, artifact: FlowArtifactBinding, bindings: [FlowArtifactBinding]) {
        let issuer = try ProducerIdentity(kind: .engine, identifier: "retained-scope-fixture", version: "1")
        let executable = try #require(Bundle.main.executableURL)
        let tool = try write(Data(contentsOf: executable), name: "tool-image", root: root, format: .unknown)
        #expect(tool.digest.hexadecimalValue == provenance.producer.build)
        let process = try write(Data("scope process profile".utf8), name: "process", root: root, format: .unknown)
        let deck = try write(Data("scope timing rules".utf8), name: "deck", root: root, format: .unknown)
        let oracle = try write(Data("independent oracle fixture image".utf8), name: "oracle-image", root: root, format: .unknown)
        let oracleOutput = try write(Data("independent oracle fixture output".utf8), name: "oracle-output",
            role: .output, root: root, producer: issuer, format: .unknown)
        var scope = ToolQualificationScope(implementationID: provenance.producer.identifier,
            toolVersion: provenance.producer.version, binaryDigest: tool.digest.hexadecimalValue,
            algorithmVersion: "2.0.0", processProfileID: "scope-process",
            processProfileDigest: process.digest.hexadecimalValue, deckDigest: deck.digest.hexadecimalValue,
            pdkID: "scope-pdk", pdkDigest: pdk.digest.hexadecimalValue,
            oracle: .init(implementationID: "scope-oracle", version: "1", binaryDigest: oracle.digest.hexadecimalValue))
        let qualificationID = "native-scope-fixture"
        // Canonical qualification result dates must preserve the fixture chronology exactly.
        let at = Date(timeIntervalSince1970: evaluatedAt.timeIntervalSince1970.rounded(.down) - 1)
        let coverage = ToolQualificationCoverage(operatingCornerIDs: ["typical"])
        let inputReferences = inputs.map(\.reference)
        let outputReferences = rawEvidence.map(\.reference)
        // Independent fixed unit-fixture policy precedes the original result observations.
        let domain = try write(Data("fixture timing completion metric".utf8), name: "metric-domain", root: root)
        let requirement = try write(Data("fixture completion scalar must equal one".utf8), name: "metric-requirement", root: root)
        let definition = try write(ToolQualificationMetricDefinition(metricID: "complete", unitID: "fixture-scalar",
            extractionID: "fixture-timing-completion", domainArtifact: domain.reference).canonicalData(),
            name: "metric-definition", root: root)
        let criterion = try write(ToolQualificationMetricCriterion(purpose: .implementationCorrelation,
            metricDefinitionArtifact: definition.reference, requirementArtifact: requirement.reference,
            referenceValue: 1, comparisonRule: .absolute(maximumError: 0)).canonicalData(), name: "criterion", root: root)
        let agreement = try write(ToolQualificationMetricCriterion(purpose: .implementationCorrelation,
            metricDefinitionArtifact: definition.reference, requirementArtifact: requirement.reference,
            referenceValue: nil, comparisonRule: .absolute(maximumError: 0)).canonicalData(), name: "agreement", root: root)
        let policy = try write(ToolQualificationAssessmentPolicy(policyID: "retained-scope-fixture-policy", requirements: [
            .init(caseID: "retained-binding", metricID: "complete", inputArtifacts: inputReferences, phaseIDs: ["timing"],
                metricDefinitionArtifact: definition.reference, applicability: .primaryAndOracle,
                primaryCriterionArtifact: criterion.reference, oracleCriterionArtifact: criterion.reference,
                agreementCriterionArtifact: agreement.reference)
        ]).canonicalData(), name: "assessment-policy", root: root)
        scope.assessmentPolicyArtifact = policy.reference
        let assessmentBindings = [domain, requirement, definition, criterion, agreement, policy]
        let assessmentInputs = inputReferences + assessmentBindings.map(\.reference)
        let primaryOriginal = try write(ToolQualificationCaseExecution(caseID: "retained-binding",
            executionID: "scope-primary", producer: provenance.producer, executableArtifact: tool.reference,
            inputArtifacts: inputReferences, phaseIDs: ["timing"], metricPhaseIDs: ["complete": ["timing"]],
            metricDefinitionArtifacts: ["complete": definition.reference],
            modelReceiptArtifacts: [], observedMetrics: ["complete": 1]).canonicalData(),
            name: "primary-original", role: .output, root: root, producer: provenance.producer)
        let oracleProducer = try ProducerIdentity(kind: .engine, identifier: "scope-oracle", version: "1")
        let oracleOriginal = try write(ToolQualificationCaseExecution(caseID: "retained-binding",
            executionID: "scope-oracle", producer: oracleProducer, executableArtifact: oracle.reference,
            inputArtifacts: inputReferences, phaseIDs: ["timing"], metricPhaseIDs: ["complete": ["timing"]],
            metricDefinitionArtifacts: ["complete": definition.reference],
            modelReceiptArtifacts: [], observedMetrics: ["complete": 1]).canonicalData(),
            name: "oracle-original", role: .output, root: root, producer: oracleProducer)
        let outcome = ToolQualificationCaseOutcome(caseID: "retained-binding",
            originalExecutionArtifact: primaryOriginal.reference, coverageTags: ["host-binding"],
            comparisons: [.init(metricID: "complete", observed: 1, expected: 1, criterionArtifact: criterion.reference)])
        let oracleOutcome = ToolQualificationCaseOutcome(caseID: outcome.caseID,
            originalExecutionArtifact: oracleOriginal.reference,
            coverageTags: outcome.coverageTags, comparisons: outcome.comparisons)
        let corpus = ToolCorpusQualificationResult(resultID: "scope-corpus", qualificationID: qualificationID,
            toolID: scope.implementationID, scope: scope, issuer: issuer, inputArtifacts: assessmentInputs,
            outputArtifacts: outputReferences + [primaryOriginal.reference], coverage: coverage, cases: [outcome], checkedAt: at)
        let comparison = ToolOracleCaseComparison(caseID: outcome.caseID, primary: outcome, oracle: oracleOutcome,
            agreementComparisons: [.init(metricID: "complete", primaryObserved: 1, oracleObserved: 1, criterionArtifact: agreement.reference)])
        let oracleResult = ToolOracleQualificationResult(resultID: "scope-oracle", qualificationID: qualificationID,
            primaryToolID: scope.implementationID, oracleToolID: "scope-oracle", scope: scope, issuer: issuer,
            inputArtifacts: assessmentInputs, primaryOutputArtifacts: outputReferences + [primaryOriginal.reference],
            oracleOutputArtifacts: [oracleOutput.reference, oracleOriginal.reference], coverage: coverage, cases: [comparison], checkedAt: at)
        let health = ToolHealthQualificationResult(resultID: "scope-health", qualificationID: qualificationID,
            toolID: scope.implementationID, scope: scope, issuer: issuer, inputArtifacts: assessmentInputs,
            outputArtifacts: outputReferences, checkedAt: at)
        let corpusData = try corpus.canonicalData()
        #expect(try ToolCorpusQualificationResult.decodeCanonical(from: corpusData).checkedAt == at)
        let corpusBinding = try write(corpusData, name: "corpus", role: .output, root: root, producer: issuer)
        let oracleBinding = try write(oracleResult.canonicalData(), name: "oracle", role: .output, root: root, producer: issuer)
        let healthBinding = try write(health.canonicalData(), name: "health", role: .output, root: root, producer: issuer)
        let bindings = assessmentBindings + [tool, process, deck, oracle, oracleOutput, primaryOriginal, oracleOriginal, corpusBinding, oracleBinding, healthBinding]
        let retained = RetainedReader(store: store, bindings: inputs + rawEvidence + bindings)
        let build = ToolProcessQualificationEvidenceBuildRequest(qualificationID: qualificationID,
            toolID: scope.implementationID, scope: scope,
            identityArtifacts: .init(toolExecutable: tool.reference, processProfile: process.reference,
                pdk: pdk.reference, ruleDeck: deck.reference, oracleExecutable: oracle.reference),
            corpusResultArtifacts: [corpusBinding.reference], oracleResultArtifacts: [oracleBinding.reference],
            healthResultArtifacts: [healthBinding.reference], inputArtifacts: assessmentInputs,
            outputArtifacts: outputReferences + [oracleOutput.reference, primaryOriginal.reference, oracleOriginal.reference], requiredOperatingCornerIDs: ["typical"],
            qualifiedAt: at, expiresAt: evaluatedAt.addingTimeInterval(60))
        let evidence = try await ToolProcessQualificationEvidenceBuilder().build(build, reading: retained, at: evaluatedAt)
        // Match the host process-evidence stage's ordinary Codable persistence contract.
        let evidenceData = try JSONEncoder().encode(evidence)
        #expect(try JSONDecoder().decode(ToolProcessQualificationEvidence.self, from: evidenceData) == evidence)
        let artifact = try write(evidenceData, name: "qualification", role: .output, root: root, producer: issuer)
        return (evidence, artifact, bindings)
    }

    private static func writeInputs(root: URL, hasLoss: Bool) throws {
        let design = """
        {"schemaVersion":1,"topDesignName":"top","ports":[{"name":"in","direction":"input"},{"name":"out","direction":"output"}],"instances":[{"name":"U1","cell":"INV","connections":{"A":"in","Y":"out"}}],"nets":[]}
        """
        let library = """
        library (scope) {
          time_unit : "1ns";
          capacitive_load_unit (1, pf);
          cell (INV) {
            pin (A) { direction : input; capacitance : 0.01; }
            pin (Y) { direction : output;
              timing () { related_pin : "A"; timing_sense : negative_unate;
                cell_rise (t) { index_1 ("0.1"); index_2 ("0.0"); values ("1.0"); }
                cell_fall (t) { index_1 ("0.1"); index_2 ("0.0"); values ("1.0"); }
              }
            }
          }
        }
        """
        let constraints = """
        create_clock -name clk -period 10ns [get_ports in]
        set_input_delay 1ns -clock clk [get_ports in]
        set_output_delay 2ns -clock clk [get_ports out]
        """
        let spef = """
        *SPEF "IEEE 1481-1998"
        *CAP_UNIT 1 PF
        *RES_UNIT 1 OHM
        *D_NET out \(hasLoss ? "0.03" : "0.01")
        *CONN
        *P out O
        *CAP
        1 out 0.01
        \(hasLoss ? "2 out:1 out:2 0.02" : "")
        *RES
        1 out:1 out:2 100
        *END
        """
        for (name, value) in [("design.json", design), ("library.lib", library),
                              ("constraints.sdc", constraints), ("input.spef", spef)] {
            try Data(value.utf8).write(to: root.appending(path: name), options: .atomic)
        }
        let libraryData = Data(library.utf8)
        let manifest = PDKManifest(processID: "scope-process", version: "1",
            assets: [.init(assetID: "liberty", role: .model, path: "library.lib", kind: .model, format: .liberty,
                sha256: try SHA256ContentDigester().digest(data: libraryData, using: .sha256).hexadecimalValue,
                byteCount: Int64(libraryData.count), cornerIDs: ["typical"])],
            layers: [.init(layerID: "metal1", name: "M1", number: 1, purpose: .metal, isRoutingLayer: true)],
            devices: [.init(deviceID: "inv", modelName: "INV", terminals: [
                .init(name: "A", role: .input, order: 0), .init(name: "Y", role: .output, order: 1)])],
            corners: [.init(cornerID: "typical", pvt: .init(process: .init(name: "tt", nominal: true),
                voltage: 1, temperatureCelsius: 25), assetIDs: ["liberty"], viewMappings: ["liberty": "liberty"])],
            crossViewMappings: [.init(mappingID: "inv-liberty", view: .liberty, assetID: "liberty",
                deviceIDs: ["inv"], cornerIDs: ["typical"])])
        try PDKManifestCodec.encode(manifest).write(to: root.appending(path: "pdk.json"), options: .atomic)
    }
}
