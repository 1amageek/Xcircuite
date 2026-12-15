import DesignFlowKernel
import CircuiteFoundation
import ElectricalSignoffCore
import ElectricalSignoffEngine
import ElectricalSignoffEvidence
import Foundation
import LogicIR
import LogicDesignSerialization
import PDKCore
import PhysicalDesignCore
import ReleaseCore
import Testing
import ToolQualification
@testable import Xcircuite

@Suite("Electrical signoff flow executor")
struct ElectricalSignoffFlowStageExecutorTests {
    @Test("maps completed per-axis envelopes to passed flow gates", .timeLimit(.minutes(1)))
    func mapsCompletedEnvelopes() async throws {
        let runID = "electrical-flow-run"
        let (store, context) = try await makeContext(runID: runID)
        let request = try await makeRequest(runID: runID, store: store)
        let executor = ElectricalSignoffFlowStageExecutor(
            stageID: "electrical-signoff",
            request: request,
            axes: [.erc, .esd],
            engine: StubElectricalSignoffEngine()
        )
        let result = try await executor.execute(
            stage: FlowStageDefinition(stageID: "electrical-signoff", displayName: "Electrical signoff"),
            context: context
        )

        #expect(result.status == FlowStageStatus.succeeded)
        #expect(result.gates.map(\.status) == [FlowGateStatus.passed, .passed, .passed])
        #expect(result.gates.map(\.gateID) == ["erc", "esd", "artifact-integrity"])
        let runResultReference = try #require(
            result.artifacts.first { $0.artifactID == "electrical-signoff-run-result" }
        )
        #expect(runResultReference.digest.hexadecimalValue.count == 64)
        try await expectVerifiedLocalBinding(
            runResultReference,
            expectedPath: ".xcircuite/runs/\(runID)/stages/electrical-signoff/electrical-signoff/run-result.json",
            store: store
        )
        let persistedRunResult = try await store.readJSON(
            ElectricalSignoffRunResult.self,
            from: runResultReference
        )
        #expect(persistedRunResult.evidence.provenance.inputs.count == 3)
        #expect(runResultReference.producer == persistedRunResult.provenance.producer)
        let evidenceBindings = result.artifacts.filter {
            $0.logicalID.hasPrefix("stub-electrical-")
        }
        #expect(evidenceBindings.count == 2)
        #expect(evidenceBindings.allSatisfy {
            $0.producer == persistedRunResult.provenance.producer
        })
    }

    @Test("failed electrical axes retain a typed repair plan artifact", .timeLimit(.minutes(1)))
    func failedAxisPersistsRepairPlan() async throws {
        let runID = "electrical-repair-plan-run"
        let (store, context) = try await makeContext(runID: runID)
        let request = try await makeRequest(runID: runID, store: store)
        let executor = ElectricalSignoffFlowStageExecutor(
            stageID: "electrical-signoff",
            request: request,
            axes: [.erc],
            engine: RepairCandidateElectricalSignoffEngine()
        )
        let result = try await executor.execute(
            stage: FlowStageDefinition(stageID: "electrical-signoff", displayName: "Electrical signoff"),
            context: context
        )

        #expect(result.status == FlowStageStatus.failed)
        let reference = try #require(result.artifacts.first { $0.artifactID == "electrical-signoff-repair-plan" }, "\(result.diagnostics)")
        try await expectVerifiedLocalBinding(
            reference,
            expectedPath: ".xcircuite/runs/\(runID)/stages/electrical-signoff/electrical-signoff/repair-plan.json",
            store: store
        )
        let plan = try await store.readJSON(
            ElectricalSignoffRepairPlan.self,
            from: reference
        )
        #expect(plan.candidates.count == 1)
        #expect(plan.candidates.first?.axis == .erc)
        #expect(plan.candidates.first?.entity == "U1:VDD")
        #expect(plan.candidates.first?.actions == ["insert_domain_isolation"])
        #expect(plan.applicationPolicy.contains("new immutable design revision"))
    }

    @Test("corpus stage persists raw artifact-bound observations", .timeLimit(.minutes(1)))
    func corpusStagePersistsRawObservations() async throws {
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "electrical-qualification-flow-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let runID = "electrical-qualification-flow-run"
        let (store, context) = try await makeContext(root: root, runID: runID)
        let request = try await makeRequest(runID: runID, store: store)
        let specification = ElectricalSignoffCorpusSpec(
            corpusID: "electrical-flow-corpus",
            corpusVersion: "1",
            pdkDigest: request.pdk.digest,
            cases: [ElectricalSignoffCorpusCase(
                caseID: "clean-erc",
                kind: .positive,
                axis: .erc,
                request: request,
                expected: ElectricalSignoffExpectedObservation(status: .completed, violationCount: 0)
            )]
        )
        try JSONEncoder().encode(specification).write(to: root.appending(path: "qualification.json"))
        let executor = ElectricalSignoffCorpusFlowStageExecutor(
            requestInput: .path("qualification.json"),
            runner: ElectricalSignoffCorpusRunner(engine: StubElectricalSignoffEngine())
        )
        let result = try await executor.execute(
            stage: FlowStageDefinition(stageID: "electrical-signoff.corpus", displayName: "Electrical corpus"),
            context: context
        )

        #expect(result.status == FlowStageStatus.succeeded)
        #expect(result.gates.map(\.status) == [FlowGateStatus.passed])
        #expect(result.artifacts.count == 3)
        let inputManifestReference = try #require(result.artifacts.first {
            $0.artifactID == "electrical-signoff-input-manifest"
        })
        try await expectVerifiedLocalBinding(inputManifestReference, store: store)
        let inputManifest = try await store.readJSON(
            ElectricalSignoffInputArtifactManifest.self,
            from: inputManifestReference
        )
        try inputManifest.validate()
        #expect(inputManifest.inputArtifacts.count == 1)
        let specificationBinding = try #require(inputManifest.inputArtifacts.first)
        try await expectVerifiedLocalBinding(
            specificationBinding,
            expectedPath: "qualification.json",
            store: store
        )
        let reportReference = try #require(result.artifacts.first {
            $0.artifactID == "electrical-signoff-corpus-report"
        })
        try await expectVerifiedLocalBinding(reportReference, store: store)
        let report = try await store.readJSON(
            ElectricalSignoffCorpusReport.self,
            from: reportReference
        )
        #expect(report.passed)
        #expect(report.observationMaturity == .corpusObserved)
    }

    @Test("corpus stage retains the immutable independent oracle artifact", .timeLimit(.minutes(1)))
    func corpusStageRetainsOracleArtifact() async throws {
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "electrical-qualification-oracle-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let runID = "electrical-qualification-oracle-run"
        let (store, context) = try await makeContext(root: root, runID: runID)
        let request = try await makeRequest(runID: runID, store: store)
        let caseID = "clean-erc-oracle"
        let specification = ElectricalSignoffCorpusSpec(
            corpusID: "electrical-oracle-corpus",
            corpusVersion: "1",
            pdkDigest: request.pdk.digest,
            requireExternalOracleEvidence: true,
            cases: [ElectricalSignoffCorpusCase(
                caseID: caseID,
                kind: .positive,
                axis: .erc,
                request: request,
                expected: ElectricalSignoffExpectedObservation(status: .completed, violationCount: 0)
            )]
        )
        let oracleObservation = try makeOracleObservation(
            oracleID: "independent-electrical-oracle",
            toolVersion: "fixture-1",
            request: request
        )
        let oracleSet = ElectricalSignoffOracleObservationSet(
            oracleID: oracleObservation.oracleID,
            toolVersion: oracleObservation.toolVersion,
            pdkDigest: oracleObservation.pdkDigest,
            observations: [
                ElectricalSignoffOracleObservationSet.Entry(
                    caseID: caseID,
                    observation: oracleObservation
                ),
            ]
        )
        try JSONEncoder().encode(specification).write(to: root.appending(path: "qualification.json"))
        try JSONEncoder().encode(oracleSet).write(to: root.appending(path: "oracle.json"))
        let executor = ElectricalSignoffCorpusFlowStageExecutor(
            requestInput: .path("qualification.json"),
            oracleInput: .path("oracle.json"),
            runner: ElectricalSignoffCorpusRunner(
                engine: StubElectricalSignoffEngine(),
                oracle: try LocalElectricalSignoffOracle(observationSet: oracleSet)
            )
        )
        let result = try await executor.execute(
            stage: FlowStageDefinition(stageID: "electrical-signoff.corpus", displayName: "Electrical corpus"),
            context: context
        )

        #expect(result.status == FlowStageStatus.succeeded)
        let inputManifestReference = try #require(result.artifacts.first {
            $0.artifactID == "electrical-signoff-input-manifest"
        })
        try await expectVerifiedLocalBinding(inputManifestReference, store: store)
        let inputManifest = try await store.readJSON(
            ElectricalSignoffInputArtifactManifest.self,
            from: inputManifestReference
        )
        try inputManifest.validate()
        #expect(inputManifest.inputArtifacts.count == 2)
        let inputPaths = try Set(inputManifest.inputArtifacts.map {
            try $0.requireLocalRelativePath().stringValue
        })
        #expect(inputPaths == Set(["qualification.json", "oracle.json"]))
        let oracleReference = try #require(result.artifacts.first { $0.artifactID == "electrical-signoff-oracle-observations" })
        #expect(oracleReference.digest.hexadecimalValue.count == 64)
        try await expectVerifiedLocalBinding(
            oracleReference,
            expectedPath: "oracle.json",
            store: store
        )
        let reportReference = try #require(result.artifacts.first { $0.artifactID == "electrical-signoff-corpus-report" })
        let report = try await store.readJSON(
            ElectricalSignoffCorpusReport.self,
            from: reportReference
        )
        #expect(report.observationMaturity == .oracleCorrelated)
    }

    @Test("corpus stage executes an external oracle process and retains process observations", .timeLimit(.minutes(1)))
    func corpusStageExecutesExternalOracleProcess() async throws {
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "electrical-qualification-external-oracle-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let runID = "electrical-qualification-external-oracle-run"
        let (store, context) = try await makeContext(root: root, runID: runID)
        let request = try await makeRequest(runID: runID, store: store)
        let caseID = "clean-erc-external-oracle"
        let specification = ElectricalSignoffCorpusSpec(
            corpusID: "electrical-external-oracle-corpus",
            corpusVersion: "1",
            pdkDigest: request.pdk.digest,
            requireExternalOracleEvidence: true,
            cases: [ElectricalSignoffCorpusCase(
                caseID: caseID,
                kind: .positive,
                axis: .erc,
                request: request,
                expected: ElectricalSignoffExpectedObservation(status: .completed, violationCount: 0)
            )]
        )
        let oracleObservation = try makeOracleObservation(
            oracleID: "external-electrical-oracle",
            toolVersion: "fixture-1",
            request: request
        )
        let oracleSet = ElectricalSignoffOracleObservationSet(
            oracleID: oracleObservation.oracleID,
            toolVersion: oracleObservation.toolVersion,
            pdkDigest: oracleObservation.pdkDigest,
            observations: [
                ElectricalSignoffOracleObservationSet.Entry(
                    caseID: caseID,
                    observation: oracleObservation
                ),
            ]
        )
        let specURL = root.appending(path: "qualification.json")
        let sourceOracleURL = root.appending(path: "external-oracle-source.json")
        try JSONEncoder().encode(specification).write(to: specURL)
        try JSONEncoder().encode(oracleSet).write(to: sourceOracleURL)
        let configuration = ElectricalSignoffOracleProcessConfiguration(
            executablePath: "/bin/sh",
            arguments: [
                "-c",
                "test -f \"{{specPath}}\" && cp \"$0\" \"$1\" && echo oracle-complete",
                sourceOracleURL.path(percentEncoded: false),
                "{{outputPath}}",
            ],
            workingDirectoryPath: ".",
            timeoutSeconds: 10
        )
        let executor = ElectricalSignoffCorpusFlowStageExecutor(
            requestInput: .path("qualification.json"),
            oracleProcessConfiguration: configuration,
            runner: ElectricalSignoffCorpusRunner(engine: StubElectricalSignoffEngine())
        )
        let result = try await executor.execute(
            stage: FlowStageDefinition(stageID: "electrical-signoff.corpus", displayName: "Electrical corpus"),
            context: context
        )

        #expect(result.status == FlowStageStatus.succeeded)
        #expect(result.artifacts.contains { $0.artifactID == "electrical-signoff-oracle-stdout" })
        #expect(result.artifacts.contains { $0.artifactID == "electrical-signoff-oracle-stderr" })
        let executionReference = try #require(result.artifacts.first { $0.artifactID == "electrical-signoff-oracle-execution" })
        try await expectVerifiedLocalBinding(executionReference, store: store)
        let execution = try await store.readJSON(
            ElectricalSignoffOracleProcessExecution.self,
            from: executionReference
        )
        #expect(execution.status == "completed")
        #expect(execution.exitCode == 0)
        #expect(execution.arguments.contains { $0.contains("oracle-complete") })

        let oracleReference = try #require(result.artifacts.first { $0.artifactID == "electrical-signoff-oracle-observations" })
        try await expectVerifiedLocalBinding(oracleReference, store: store)
        #expect(try await store.loadArtifactContent(for: oracleReference).isEmpty == false)
        #expect(result.artifacts.contains { $0 == executionReference })
        #expect(result.artifacts.contains { $0 == oracleReference })
    }

    @Test("corpus stage reports external oracle process failures with retained observations", .timeLimit(.minutes(1)))
    func corpusStageReportsExternalOracleProcessFailure() async throws {
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "electrical-qualification-external-oracle-failure-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let runID = "electrical-qualification-external-oracle-failure-run"
        let (store, context) = try await makeContext(root: root, runID: runID)
        let request = try await makeRequest(runID: runID, store: store)
        let specification = ElectricalSignoffCorpusSpec(
            corpusID: "electrical-external-oracle-failure-corpus",
            corpusVersion: "1",
            pdkDigest: request.pdk.digest,
            requireExternalOracleEvidence: true,
            cases: [ElectricalSignoffCorpusCase(
                caseID: "clean-erc-external-oracle-failure",
                kind: .positive,
                axis: .erc,
                request: request,
                expected: ElectricalSignoffExpectedObservation(status: .completed, violationCount: 0)
            )]
        )
        try JSONEncoder().encode(specification).write(to: root.appending(path: "qualification.json"))
        let configuration = ElectricalSignoffOracleProcessConfiguration(
            executablePath: "/bin/sh",
            arguments: [
                "-c",
                "echo oracle-failed >&2; exit 7 # {{specPath}} {{outputPath}}",
            ],
            workingDirectoryPath: ".",
            timeoutSeconds: 10
        )
        let executor = ElectricalSignoffCorpusFlowStageExecutor(
            requestInput: .path("qualification.json"),
            oracleProcessConfiguration: configuration,
            runner: ElectricalSignoffCorpusRunner(engine: StubElectricalSignoffEngine())
        )
        let result = try await executor.execute(
            stage: FlowStageDefinition(stageID: "electrical-signoff.corpus", displayName: "Electrical corpus"),
            context: context
        )

        #expect(result.status == FlowStageStatus.failed)
        #expect(result.diagnostics.first?.code == "ELECTRICAL_SIGNOFF_EXTERNAL_ORACLE_PROCESS_FAILED")
        #expect(result.artifacts.contains { $0.artifactID == "electrical-signoff-oracle-stdout" })
        #expect(result.artifacts.contains { $0.artifactID == "electrical-signoff-oracle-stderr" })
        let executionReference = try #require(result.artifacts.first { $0.artifactID == "electrical-signoff-oracle-execution" })
        try await expectVerifiedLocalBinding(executionReference, store: store)
        let execution = try await store.readJSON(
            ElectricalSignoffOracleProcessExecution.self,
            from: executionReference
        )
        #expect(execution.status == "failed")
        #expect(execution.exitCode == 7)
    }

    @Test("corpus execution does not create approval authority", .timeLimit(.minutes(1)))
    func corpusExecutionDoesNotCreateApprovalAuthority() async throws {
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "electrical-corpus-boundary-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let runID = "electrical-corpus-boundary-run"
        let (store, context) = try await makeContext(root: root, runID: runID)
        let request = try await makeRequest(runID: runID, store: store)
        let specification = ElectricalSignoffCorpusSpec(
            corpusID: "electrical-boundary-corpus",
            corpusVersion: "1",
            pdkDigest: request.pdk.digest,
            cases: [ElectricalSignoffCorpusCase(
                caseID: "clean-erc",
                kind: .positive,
                axis: .erc,
                request: request,
                expected: ElectricalSignoffExpectedObservation(status: .completed, violationCount: 0)
            )]
        )
        try JSONEncoder().encode(specification).write(to: root.appending(path: "corpus.json"))
        let result = try await ElectricalSignoffCorpusFlowStageExecutor(
            requestInput: .path("corpus.json"),
            runner: ElectricalSignoffCorpusRunner(engine: StubElectricalSignoffEngine())
        ).execute(
            stage: FlowStageDefinition(stageID: "electrical-signoff.corpus", displayName: "Electrical corpus"),
            context: context
        )

        #expect(result.status == .succeeded)
        #expect(result.gates.map(\.gateID) == ["corpus-observations"])
        #expect(result.gates.contains { $0.gateID == "approval" } == false)
    }

    @Test("electrical catalog delegates release authority to ReleaseEngine", .timeLimit(.minutes(1)))
    func electricalCatalogDelegatesReleaseAuthority() async throws {
        let electrical = try #require(
            try XcircuiteEnginePackageCatalog.descriptors.first { $0.packageID == "ElectricalSignoffEngine" }
        )
        let release = try #require(
            try XcircuiteEnginePackageCatalog.descriptors.first { $0.packageID == "ReleaseEngine" }
        )

        #expect(electrical.stageIDs.contains("electrical-signoff.corpus"))
        #expect(electrical.stageIDs.contains { $0.contains("qualification") || $0.contains("release") } == false)
        #expect(release.stageIDs == ["release.authorization", "release.signoff", "release.tapeout"])
    }

    private func makeContext(
        runID: String
    ) async throws -> (store: XcircuiteWorkspaceStore, context: FlowExecutionContext) {
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "electrical-flow-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return try await makeContext(root: root, runID: runID)
    }

    private func makeContext(
        root: URL,
        runID: String
    ) async throws -> (store: XcircuiteWorkspaceStore, context: FlowExecutionContext) {
        let fixture = Data("source".utf8)
        for path in ["design.json", "layout.json", "pdk.json"] {
            let url = root.appending(path: path)
            if !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
                try fixture.write(to: url, options: .atomic)
            }
        }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        _ = try await prepareTestRun(runID: runID, store: store)
        let manifest = try await store.loadManifest()
        let context = FlowExecutionContext(
            workspaceID: try FlowWorkspaceID(rawValue: manifest.identity.projectID),
            runID: runID,
            infrastructure: store,
            toolRegistry: ToolRegistry(),
            healthResults: [:]
        )
        return (store, context)
    }

    private func makeRequest(
        runID: String,
        store: XcircuiteWorkspaceStore
    ) async throws -> ElectricalSignoffRequest {
        let designBinding = try await store.makeArtifactBinding(
            forProjectRelativePath: "design.json",
            logicalID: "electrical-input",
            role: .input,
            kind: .netlist,
            format: .json
        )
        let layoutBinding = try await store.makeArtifactBinding(
            forProjectRelativePath: "layout.json",
            logicalID: "electrical-layout",
            role: .input,
            kind: .layout,
            format: .json
        )
        let pdkBinding = try await store.makeArtifactBinding(
            forProjectRelativePath: "pdk.json",
            logicalID: "electrical-pdk",
            role: .input,
            kind: .technology,
            format: .json
        )
        return ElectricalSignoffRequest(
            runID: runID,
            inputBindings: try [designBinding, layoutBinding, pdkBinding].map {
                try ElectricalArtifactBinding(
                    logicalID: $0.logicalID,
                    reference: $0.reference,
                    availability: $0.availability
                )
            },
            design: LogicDesignReference(
                artifact: designBinding.reference,
                topDesignName: "top",
                designDigest: "design"
            ),
            physicalDesign: PhysicalDesignReference(
                layoutArtifact: try PhysicalDesignArtifactBinding(
                    logicalID: layoutBinding.logicalID,
                    reference: layoutBinding.reference,
                    availability: layoutBinding.availability
                ),
                topCell: "top",
                layoutDigest: "layout"
            ),
            pdk: try PDKReference(
                manifest: pdkBinding.reference,
                manifestLocator: try pdkBinding.localLocator(),
                processID: "fixture",
                version: "1"
            )
        )
    }

    private func expectVerifiedLocalBinding(
        _ binding: FlowArtifactBinding,
        expectedPath: String? = nil,
        store: XcircuiteWorkspaceStore
    ) async throws {
        #expect(binding.availability.artifactID == binding.reference.id)
        #expect(try binding.requireLocalRootID() == store.artifactRootID)
        if let expectedPath {
            #expect(try binding.requireLocalRelativePath().stringValue == expectedPath)
        }
        let integrity = try await store.verify(binding)
        #expect(integrity.isVerified)
    }

    private func makeOracleObservation(
        oracleID: String,
        toolVersion: String,
        request: ElectricalSignoffRequest
    ) throws -> ElectricalSignoffOracleObservation {
        let inputBinding = try #require(request.inputBindings.first)
        let evidenceBinding = try request.requireBinding(
            for: request.physicalDesign.layoutArtifact.reference
        )
        return ElectricalSignoffOracleObservation(
            oracleID: oracleID,
            toolVersion: toolVersion,
            pdkDigest: request.pdk.digest,
            status: .completed,
            violationCount: 0,
            inputBindings: [inputBinding],
            artifactBindings: [evidenceBinding],
            evidenceBinding: evidenceBinding
        )
    }

}

private struct StubElectricalSignoffEngine: ElectricalSignoffExecuting {
    func execute(
        _ request: ElectricalSignoffRequest,
        axes: [ElectricalSignoffAnalysisAxis]
    ) async throws -> ElectricalSignoffRunResult {
        let metadata = try makeElectricalProvenance(
            identifier: "stub-electrical-signoff",
            inputs: request.executionInputArtifacts,
            startedAt: 1,
            completedAt: 1
        )
        let results: [ElectricalSignoffAnalysisAxis: ElectricalSignoffResult] = Dictionary(uniqueKeysWithValues: try axes.map { axis in
            let payload = makeCompletedPayload(
                request: request,
                axis: axis,
                findings: []
            )
            let artifact = try makeStubElectricalArtifact(
                request: request,
                axis: axis
            )
            let result = try ElectricalSignoffResult(
                schemaVersion: ElectricalSignoffResult.currentSchemaVersion,
                runID: request.runID,
                status: .completed,
                artifactBindings: [artifact],
                provenance: metadata,
                payload: payload
            )
            return (axis, result)
        })
        return try ElectricalSignoffRunResult(
            runID: request.runID,
            status: .completed,
            axisResults: results,
            provenance: try makeElectricalProvenance(
                identifier: "stub-electrical-signoff-run",
                inputs: request.executionInputArtifacts,
                supportingTools: [metadata.producer],
                startedAt: 1,
                completedAt: 1
            )
        )
    }
}

private struct RepairCandidateElectricalSignoffEngine: ElectricalSignoffExecuting {
    func execute(
        _ request: ElectricalSignoffRequest,
        axes: [ElectricalSignoffAnalysisAxis]
    ) async throws -> ElectricalSignoffRunResult {
        let metadata = try makeElectricalProvenance(
            identifier: "repair-stub",
            inputs: request.executionInputArtifacts,
            startedAt: 1,
            completedAt: 1
        )
        let results: [ElectricalSignoffAnalysisAxis: ElectricalSignoffResult] = Dictionary(uniqueKeysWithValues: try axes.map { axis in
            let payload = makeCompletedPayload(
                request: request,
                axis: axis,
                findings: [.init(code: "fixture.erc.domain-isolation", severity: .error,
                    message: "Domain isolation is missing.", entity: "U1:VDD",
                    suggestedActions: ["insert_domain_isolation"])],
                repairCandidates: [ElectricalSignoffPayload.RepairCandidate(
                    candidateID: "repair-erc-1",
                    kind: "connect-domain-isolation",
                    entity: "U1:VDD",
                    rationale: "The failing domain connection requires an explicit isolation repair.",
                    actions: ["insert_domain_isolation"]
                )]
            )
            let artifact = try makeStubElectricalArtifact(
                request: request,
                axis: axis
            )
            return (axis, try ElectricalSignoffResult(
                schemaVersion: ElectricalSignoffResult.currentSchemaVersion,
                runID: request.runID,
                status: .completed,
                artifactBindings: [artifact],
                provenance: metadata,
                payload: payload
            ))
        })
        return try ElectricalSignoffRunResult(
            runID: request.runID,
            status: .completed,
            axisResults: results,
            provenance: try makeElectricalProvenance(
                identifier: "repair-stub-run",
                inputs: request.executionInputArtifacts,
                supportingTools: [metadata.producer],
                startedAt: 1,
                completedAt: 1
            )
        )
    }
}

private func makeCompletedPayload(
    request: ElectricalSignoffRequest,
    axis: ElectricalSignoffAnalysisAxis,
    findings: [ElectricalSignoffPayload.Finding],
    repairCandidates: [ElectricalSignoffPayload.RepairCandidate] = []
) -> ElectricalSignoffPayload {
    let coverageEntityID = "fixture:\(axis.rawValue)"
    return ElectricalSignoffPayload(
        violationCount: findings.count,
        axis: axis,
        findings: findings,
        repairCandidates: repairCandidates,
        provenance: ElectricalSignoffPayload.Provenance(
            designDigest: request.design.designDigest,
            layoutDigest: request.physicalDesign.layoutDigest,
            pdkDigest: request.pdk.digest,
            parasiticDigest: request.parasitics?.digest.hexadecimalValue,
            topCell: request.physicalDesign.topCell,
            inputArtifactIDs: request.executionInputArtifacts.map(\.id.description).sorted()
        ),
        analysisCoverage: .init(
            expectedEntityIDs: [coverageEntityID],
            analyzedEntityIDs: [coverageEntityID]
        )
    )
}

private func makeStubElectricalArtifact(
    request: ElectricalSignoffRequest,
    axis: ElectricalSignoffAnalysisAxis
) throws -> ElectricalArtifactBinding {
    let sourceBinding = try request.requireBinding(
        for: request.physicalDesign.layoutArtifact.reference
    )
    let reference = ArtifactReference(
        id: sourceBinding.reference.id,
        descriptor: ArtifactDescriptor(
            role: .output,
            kind: .report,
            format: .json
        )
    )
    return try ElectricalArtifactBinding(
        logicalID: "stub-electrical-\(axis.rawValue)-evidence",
        reference: reference,
        availability: sourceBinding.availability
    )
}

private func makeElectricalProvenance(
    identifier: String,
    inputs: [ArtifactReference] = [],
    supportingTools: [ProducerIdentity] = [],
    startedAt: TimeInterval,
    completedAt: TimeInterval
) throws -> ExecutionProvenance {
    try ExecutionProvenance(
        producer: try ProducerIdentity(
            kind: .engine,
            identifier: identifier,
            version: "1",
            build: String(repeating: "e", count: 64)
        ),
        supportingTools: supportingTools,
        inputs: inputs,
        invocation: try .inProcess(entryPoint: "XcircuiteTests.\(identifier)"),
        environment: try ExecutionEnvironmentFingerprint(
            platform: "test",
            architecture: "test",
            toolchain: "test",
            environmentDigest: ContentDigest(
                algorithm: .sha256,
                hexadecimalValue: String(repeating: "f", count: 64)
            )
        ),
        startedAt: Date(timeIntervalSince1970: startedAt),
        completedAt: Date(timeIntervalSince1970: completedAt)
    )
}
