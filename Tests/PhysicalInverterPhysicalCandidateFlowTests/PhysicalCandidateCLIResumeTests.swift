import CircuiteFoundation
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import PhysicalInverterCharacterizationSupport
import SignoffToolSupport
import Testing
import Xcircuite

@Suite("Built CLI same-candidate availability repair and human resume", .timeLimit(.minutes(5)))
struct PhysicalCandidateCLIResumeTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LSI_SAME_CANDIDATE_OUTPUT_ROOT"] != nil))
    func prepareFreshCandidateForStudioResume() async throws {
        let output = URL(filePath: try #require(ProcessInfo.processInfo.environment["LSI_SAME_CANDIDATE_OUTPUT_ROOT"]))
        let fixture = try await PhysicalCandidateFixture.write()
        defer { fixture.cleanup() }
        try #require(fixture.retainsOutput && fixture.root.deletingLastPathComponent().standardizedFileURL.path == output.standardizedFileURL.path)
        let database = try await PhysicalCandidateDatabase.create(fixture: fixture)
        do {
            let prepared = try await prepareCandidate(fixture: fixture, database: database, prefix: "studio-\(UUID().uuidString)")
            let candidate = prepared.candidate
            let review = try #require(prepared.feedback.specs.first { $0.stageID == "physical.review" })
            let specs = prepared.feedback.specs.filter { $0.stageID != "physical.review" } + [review]
            #expect(specs.map(\.stageID) == ["pex.extract", "timing.sta", "drc.native", "signoff.lvs", "physical.review"])
            let dispatch = try await prepared.feedback.dispatchRequest(execution: candidate.execution,
                artifacts: candidate.artifacts, stages: specs.map { .init(stageID: $0.stageID,
                    displayName: $0.stageID, requiresApproval: $0.stageID == "physical.review") })
            let runtime = XcircuiteFlowRuntimeSpec(executors: specs)
            try runtime.validate(projectRoot: fixture.root)
            let ledger = try await fixture.store.loadAttestedRunLedger(runID: candidate.change.runID)
            #expect(ledger.runManifest.status == .created && ledger.plan == nil && ledger.stages.isEmpty)
            #expect(ledger.artifacts.contains(candidate.changeArtifact) && ledger.artifacts.contains(candidate.artifacts.commitExecution))
            #expect(dispatch.flowRequest.runID == candidate.change.runID && dispatch.commitExecution.designChangeID == candidate.change.changeID)
            for input in dispatch.flowRequest.stageInputs.flatMap(\.artifacts) {
                #expect((await fixture.store.verifyArtifact(input)).isVerified)
            }
            try fixture.originals()
            _ = try await fixture.store.verifiedData(for: fixture.timing.library)
            let directory = fixture.root.appending(path: "cli-resume-evidence")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try PhysicalInverterCharacterizationFixture.encode(runtime).write(to: directory.appending(path: "runtime.json"))
            try PhysicalInverterCharacterizationFixture.encode(dispatch).write(to: directory.appending(path: "dispatch.json"))
            try #require(await database.provider.close() == .closed)
            let receipt = StudioPreparationReceipt(projectRoot: fixture.root.path, runID: candidate.change.runID,
                designChange: candidate.changeArtifact, commitExecution: candidate.artifacts.commitExecution,
                originalMasterDigests: fixture.master.contentDigests, library: fixture.timing.library,
                runtimePath: directory.appending(path: "runtime.json").path, dispatchPath: directory.appending(path: "dispatch.json").path)
            let bytes = try PhysicalInverterCharacterizationFixture.encode(receipt)
            try bytes.write(to: output.appending(path: "studio-fixture.json"))
            Attachment.record(Array(bytes), named: "studio-fixture.json")
        } catch { #expect(await database.provider.close() == .closed); throw error }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LSI_XCIRCUITE_FLOW_EXECUTABLE"] != nil))
    func sameCandidateBuiltCLIAvailabilityRepairApprovalAndResume() async throws {
        let executablePath = try #require(ProcessInfo.processInfo.environment["LSI_XCIRCUITE_FLOW_EXECUTABLE"])
        try #require(FileManager.default.isExecutableFile(atPath: executablePath), "The opt-in path must name the actual built CLI.")
        let fixture = try await PhysicalCandidateFixture.write()
        defer { fixture.cleanup() }
        let database = try await PhysicalCandidateDatabase.create(fixture: fixture)
        do {
            let prepared = try await prepareCandidate(fixture: fixture, database: database, prefix: "cli")
            let base = prepared.base
            let candidate = prepared.candidate
            let feedback = prepared.feedback
            let runID = candidate.change.runID
            let reviewSpec = try #require(feedback.specs.first { $0.stageID == "physical.review" })
            let orderedSpecs = feedback.specs.filter { $0.stageID != "physical.review" } + [reviewSpec]
            let stageIDs = orderedSpecs.map(\.stageID)
            #expect(stageIDs == ["pex.extract", "timing.sta", "drc.native", "signoff.lvs", "physical.review"])
            let stages = stageIDs.map { FlowStageDefinition(stageID: $0, displayName: $0,
                requiresApproval: $0 == "physical.review") }
            let dispatch = try await feedback.dispatchRequest(execution: candidate.execution,
                artifacts: candidate.artifacts, stages: stages)
            let runtimeSpec = XcircuiteFlowRuntimeSpec(executors: orderedSpecs)
            try runtimeSpec.validate(projectRoot: fixture.root)
            let evidenceDirectory = fixture.root.appending(path: "cli-resume-evidence", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: evidenceDirectory, withIntermediateDirectories: true)
            let runtimeURL = evidenceDirectory.appending(path: "runtime.json")
            let dispatchURL = evidenceDirectory.appending(path: "dispatch.json")
            try PhysicalInverterCharacterizationFixture.encode(runtimeSpec).write(to: runtimeURL)
            try PhysicalInverterCharacterizationFixture.encode(dispatch).write(to: dispatchURL)
            let candidateBytes = try await fixture.store.verifiedData(for: candidate.changeArtifact)
            let commitBytes = try await fixture.store.verifiedData(for: candidate.artifacts.commitExecution)
            let candidateState = try await database.read(candidate.revision, parent: base)

            // This regular file obstructs the actual PEX stage's output-directory creation.
            let obstruction = fixture.root.appending(path: ".xcircuite/runs/\(runID)/stages/pex.extract/raw")
            try FileManager.default.createDirectory(at: obstruction.deletingLastPathComponent(), withIntermediateDirectories: true)
            let obstructionBytes = Data("Actual native PEX output directory is temporarily unavailable.\n".utf8)
            try obstructionBytes.write(to: obstruction)
            let cli = InvocationRunner(executablePath: executablePath, projectRoot: fixture.root, evidenceDirectory: evidenceDirectory)
            let initial = try await cli.invoke("01-verify-unavailable", ["verify-design-change",
                "--project-root", fixture.root.path, "--dispatch-request", dispatchURL.path, "--runtime-config", runtimeURL.path])
            #expect(initial.exitCode != 0)
            let failed = try await fixture.store.loadRunLedger(runID: runID)
            #expect(failed.runManifest.status == .failed)
            let failedPEX = try #require(failed.stages.first { $0.stageID == "pex.extract" })
            #expect(failedPEX.status == .failed)
            #expect(failedPEX.diagnostics.contains { $0.code == "PEX_EXECUTION_ERROR" })
            #expect(!failed.stages.contains { $0.stageID == "physical.review" })
            #expect(try Data(contentsOf: obstruction) == obstructionBytes)
            let plan = try #require(failed.plan)
            #expect(plan.stages == stages && plan.stageInputs == dispatch.flowRequest.stageInputs)
            let planBinding = try #require(failed.artifacts.first { $0.logicalID == "run-plan" })
            let planBytes = try await fixture.store.verifiedData(for: planBinding)
            let beforeFailureRevision = failed.runManifest.revision
            try await unchanged(candidate: candidate, candidateBytes: candidateBytes, commitBytes: commitBytes,
                planBinding: planBinding, planBytes: planBytes, fixture: fixture)

            // Availability repair removes only this obstruction; the candidate is immutable.
            try FileManager.default.removeItem(at: obstruction)
            let resumed = try await cli.invoke("02-resume-review", resumeArguments(root: fixture.root, runID: runID, runtimeURL: runtimeURL))
            #expect(resumed.exitCode == 0)
            let blocked = try JSONDecoder().decode(FlowRunResumeResult.self, from: resumed.standardOutputData)
            #expect(blocked.result.runID == runID && blocked.result.status == .blocked)
            #expect(blocked.result.stages.map(\.stageID) == stageIDs)
            let blockedReview = try #require(blocked.result.stages.last)
            #expect(blockedReview.stageID == "physical.review" && blockedReview.status == .blocked)
            #expect(blockedReview.diagnostics.contains { $0.code == "APPROVAL_PENDING" })
            let reviewPacket = try #require(blockedReview.artifacts.first { $0.logicalID == "physical-design-review-packet" })
            let reviewPacketBytes = try await fixture.store.verifiedData(for: reviewPacket)
            let blockedLedger = try await fixture.store.loadRunLedger(runID: runID)
            #expect(blockedLedger.runManifest.revision > beforeFailureRevision)
            let stageStarts = starts(in: blockedLedger)
            try await unchanged(candidate: candidate, candidateBytes: candidateBytes, commitBytes: commitBytes,
                planBinding: planBinding, planBytes: planBytes, fixture: fixture)

            let rejection = try await cli.invoke("03-reject-review", approvalArguments(root: fixture.root, runID: runID, verdict: "rejected"))
            #expect(rejection.exitCode == 0)
            let rejectedRecord = try JSONDecoder().decode(FlowGateApprovalResult.self, from: rejection.standardOutputData).approval
            #expect(rejectedRecord.verdict == .rejected && rejectedRecord.reviewerKind == .human)
            #expect(rejectedRecord.evidence.plan.reference == planBinding.reference)
            #expect(try await fixture.store.loadApproval(runID: runID, stageID: "physical.review") == rejectedRecord)
            let afterRejectApproval = try await fixture.store.loadRunLedger(runID: runID)
            let rejectedAction = try #require(afterRejectApproval.actions.first {
                $0.stageID == "physical.review" && $0.context.reviewDecision?.decision == "rejected"
            })
            let rejectedBinding = try #require(afterRejectApproval.artifacts.first {
                rejectedAction.outputs.contains($0.reference)
            })
            let rejectedBytes = try await fixture.store.verifiedData(for: rejectedBinding)
            #expect(try JSONDecoder().decode(FlowApprovalRecord.self, from: rejectedBytes) == rejectedRecord)
            let originalReviewBytes = try await fixture.store.verifiedData(for: rejectedRecord.evidence.stageResult)
            #expect(try JSONDecoder().decode(FlowStageResult.self, from: originalReviewBytes) == blockedReview)
            let rejectionResume = try await cli.invoke("04-resume-rejected", resumeArguments(root: fixture.root, runID: runID, runtimeURL: runtimeURL))
            #expect(rejectionResume.exitCode == 0)
            let rejected = try JSONDecoder().decode(FlowRunResumeResult.self, from: rejectionResume.standardOutputData)
            // The lower contract represents rejection as failure, refusing further advancement.
            #expect(rejected.result.status == .failed)
            let rejectedReview = try #require(rejected.result.stages.last)
            #expect(rejectedReview.stageID == "physical.review" && rejectedReview.status == .failed)
            #expect(rejectedReview.gates.contains { $0.gateID == "approval" && $0.status == .failed })
            #expect(rejectedReview.diagnostics.contains { $0.code == "STAGE_REJECTED" })
            #expect(rejectedReview.artifacts == blockedReview.artifacts)
            #expect(try await fixture.store.verifiedData(for: reviewPacket) == reviewPacketBytes)
            #expect(try await fixture.store.verifiedData(for: rejectedRecord.evidence.stageResult) == originalReviewBytes)
            #expect(try await fixture.store.verifiedData(for: rejectedBinding) == rejectedBytes)
            let rejectedLedger = try await fixture.store.loadRunLedger(runID: runID)
            #expect(starts(in: rejectedLedger) == stageStarts)
            #expect(rejectedLedger.runManifest.revision > afterRejectApproval.runManifest.revision)
            #expect(try await fixture.store.loadApproval(runID: runID, stageID: "physical.review") == rejectedRecord)
            try await unchanged(candidate: candidate, candidateBytes: candidateBytes, commitBytes: commitBytes,
                planBinding: planBinding, planBytes: planBytes, fixture: fixture)

            let approval = try await cli.invoke("05-approve-review", approvalArguments(root: fixture.root, runID: runID, verdict: "approved"))
            #expect(approval.exitCode == 0)
            let approvedRecord = try JSONDecoder().decode(FlowGateApprovalResult.self, from: approval.standardOutputData).approval
            #expect(approvedRecord.verdict == .approved && approvedRecord.reviewerKind == .human)
            #expect(approvedRecord.evidence.plan.reference == planBinding.reference)
            #expect(approvedRecord.evidence == rejectedRecord.evidence)
            let approvalLedger = try await fixture.store.loadRunLedger(runID: runID)
            #expect(approvalLedger.runManifest.revision > rejectedLedger.runManifest.revision)
            #expect(approvalLedger.approvals.filter { $0.stageID == "physical.review" } == [approvedRecord])
            #expect(approvalLedger.actions.contains(rejectedAction))
            let rejectedHistory = try #require(approvalLedger.artifacts.first {
                $0.reference == rejectedBinding.reference && $0.path.contains("/approvals/history/")
            })
            let approvedAction = try #require(approvalLedger.actions.first {
                $0.stageID == "physical.review" && $0.context.reviewDecision?.decision == "approved"
            })
            let approvedHistory = try #require(approvalLedger.artifacts.first {
                approvedAction.outputs.contains($0.reference) && $0.path.contains("/approvals/history/")
            })
            let approvedBytes = try await fixture.store.verifiedData(for: approvedHistory)
            #expect(try JSONDecoder().decode(FlowApprovalRecord.self, from: approvedBytes) == approvedRecord)
            #expect(rejectedHistory.reference != approvedHistory.reference)
            #expect(try await fixture.store.verifiedData(for: rejectedHistory) == rejectedBytes)
            #expect(try await fixture.store.verifiedData(for: approvedRecord.evidence.stageResult) == originalReviewBytes)
            #expect(try await fixture.store.verifiedData(for: reviewPacket) == reviewPacketBytes)
            let completed = try await cli.invoke("06-resume-approved", resumeArguments(root: fixture.root, runID: runID, runtimeURL: runtimeURL))
            #expect(completed.exitCode == 0)
            let final = try JSONDecoder().decode(FlowRunResumeResult.self, from: completed.standardOutputData)
            #expect(final.result.runID == runID && final.result.status == .succeeded)
            #expect(final.result.stages.map(\.stageID) == stageIDs)
            let finalLedger = try await fixture.store.loadRunLedger(runID: runID)
            #expect(finalLedger.runManifest.revision > approvalLedger.runManifest.revision)
            #expect(starts(in: finalLedger) == stageStarts)
            #expect(try await fixture.store.loadApproval(runID: runID, stageID: "physical.review") == approvedRecord)
            #expect(finalLedger.actions.contains(rejectedAction) && finalLedger.actions.contains(approvedAction))
            #expect(finalLedger.artifacts.contains(rejectedHistory) && finalLedger.artifacts.contains(approvedHistory))
            #expect(try await fixture.store.verifiedData(for: rejectedHistory) == rejectedBytes)
            #expect(try await fixture.store.verifiedData(for: approvedHistory) == approvedBytes)
            #expect(try await fixture.store.verifiedData(for: approvedRecord.evidence.stageResult) == originalReviewBytes)
            #expect(try await fixture.store.verifiedData(for: reviewPacket) == reviewPacketBytes)
            try await feedback.inspect(final.result)
            try await unchanged(candidate: candidate, candidateBytes: candidateBytes, commitBytes: commitBytes,
                planBinding: planBinding, planBytes: planBytes, fixture: fixture)
            #expect(try await database.read(candidate.revision, parent: base) == candidateState)
            #expect(try await database.handle.resolve(.named(.main)) == base)
            try fixture.originals()
            try #require(await database.provider.close() == .closed)
        } catch {
            #expect(await database.provider.close() == .closed)
            throw error
        }
    }

    private func prepareCandidate(fixture: PhysicalCandidateFixture, database: PhysicalCandidateDatabase,
        prefix: String) async throws -> (base: DesignRevisionReference,
            candidate: PhysicalCandidateDatabase.Candidate, feedback: PhysicalCandidateFeedback) {
        let prerequisites = try await database.seed()
        let baseline = try await fixture.produce(name: prefix + "-baseline", base: nil, delta: 0)
        let source: XcircuiteFlowStageExecutorSpec = .physicalDesign(.init(stageID: "physical.global-route",
            requestInput: .artifact(baseline.request), allowedStages: [.globalRouting]))
        let seedRegistry = try XcircuiteOperationRegistry(stageThenImportRegistrations:
            XcircuiteStageImportRegistrations.make(executors: [source], inputReader: fixture.store))
        let seeded = try await database.importCandidate(baseline, base: prerequisites.revision,
            name: prefix + "-baseline", registry: seedRegistry)
        _ = try await database.promoteSeed(seeded.revision, base: prerequisites.revision,
            generation: prerequisites.generation, name: prefix + "-baseline")
        let base = seeded.revision
        let original = try await database.read(base)
        let produced = try await fixture.produce(name: prefix + "-candidate", base: original.snapshot, delta: 400)
        let feedback = try await PhysicalCandidateFeedback.prepare(fixture: fixture, produced: produced, name: prefix + "-candidate")
        let candidate = try await database.importCandidate(produced, base: base, name: prefix + "-candidate",
            registry: feedback.registry())
        _ = try await database.retain(candidate)
        return (base, candidate, feedback)
    }

    private struct StudioPreparationReceipt: Encodable {
        let projectRoot: String
        let runID: String
        let designChange: FlowArtifactBinding
        let commitExecution: FlowArtifactBinding
        let originalMasterDigests: [String: String]
        let library: FlowArtifactBinding
        let runtimePath: String
        let dispatchPath: String
    }

    private func starts(in ledger: FlowRunLedger) -> [String: Int] {
        Dictionary(ledger.progressEvents.filter { $0.kind == .stageStarted }.compactMap { $0.stageID }.map { ($0, 1) }, uniquingKeysWith: +)
    }

    private func unchanged(candidate: PhysicalCandidateDatabase.Candidate, candidateBytes: Data, commitBytes: Data,
        planBinding: FlowArtifactBinding, planBytes: Data, fixture: PhysicalCandidateFixture) async throws {
        #expect(try await fixture.store.verifiedData(for: candidate.changeArtifact) == candidateBytes)
        #expect(try await fixture.store.verifiedData(for: candidate.artifacts.commitExecution) == commitBytes)
        #expect(try await fixture.store.verifiedData(for: planBinding) == planBytes)
        #expect(try JSONDecoder().decode(FlowRunPlan.self, from: planBytes).runID == candidate.change.runID)
        try fixture.originals()
    }

    private func resumeArguments(root: URL, runID: String, runtimeURL: URL) -> [String] {
        ["resume-run", "--project-root", root.path, "--run-id", runID, "--runtime-config", runtimeURL.path]
    }

    private func approvalArguments(root: URL, runID: String, verdict: String) -> [String] {
        ["approve-gate", "--project-root", root.path, "--run-id", runID, "--stage-id", "physical.review",
            "--verdict", verdict, "--reviewer", "same-candidate-cli-human", "--reviewer-kind", "human",
            "--note", "Review the same immutable native physical candidate."]
    }

    private struct InvocationRunner: Sendable {
        let executablePath: String
        let projectRoot: URL
        let evidenceDirectory: URL

        func invoke(_ name: String, _ arguments: [String]) async throws -> TimedProcessResult {
            let startedAt = Date()
            let result: TimedProcessResult
            do {
                result = try await TimedProcessRunner(timeoutSeconds: 90,
                    maximumOutputByteCount: 16 * 1_024 * 1_024, cleanupTimeoutSeconds: 2).run(
                        executableURL: URL(filePath: executablePath), arguments: arguments, workingDirectory: projectRoot)
            } catch let processError as TimedProcessError {
                if case .executionFailed(let failure) = processError {
                    if let handle = failure.cleanupHandle {
                        do { try await handle.close(timeoutSeconds: 2) }
                        catch { throw TimedProcessError.executionFailed(failure) }
                    }
                    try failure.standardOutputData.write(to: evidenceDirectory.appending(path: name + ".stdout.bin"))
                    try failure.standardErrorData.write(to: evidenceDirectory.appending(path: name + ".stderr.bin"))
                }
                throw processError
            }
            try result.standardOutputData.write(to: evidenceDirectory.appending(path: name + ".stdout.bin"))
            try result.standardErrorData.write(to: evidenceDirectory.appending(path: name + ".stderr.bin"))
            try PhysicalInverterCharacterizationFixture.encode(Invocation(executablePath: executablePath, arguments: arguments,
                workingDirectory: projectRoot.path, timeoutSeconds: 90, maximumOutputByteCount: 16 * 1_024 * 1_024,
                cleanupTimeoutSeconds: 2, exitCode: result.exitCode, startedAt: startedAt, completedAt: Date()))
                .write(to: evidenceDirectory.appending(path: name + ".json"))
            return result
        }
    }

    private struct Invocation: Encodable {
        let executablePath: String
        let arguments: [String]
        let workingDirectory: String
        let timeoutSeconds: Double
        let maximumOutputByteCount: UInt64
        let cleanupTimeoutSeconds: Double
        let exitCode: Int32
        let startedAt: Date
        let completedAt: Date
    }
}
