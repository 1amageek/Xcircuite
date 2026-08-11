import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import Testing
@testable import Xcircuite
import XcircuiteFlowCLISupport

@Suite("Candidate verification dispatcher")
struct XcircuiteVerificationDispatcherTests {
    @Test("CLI verification output retains the exact dispatch and evidence artifact")
    func cliOutputRoundTrips() async throws {
        let fixture = try VerificationDispatcherFixture()
        let dispatch = try await fixture.dispatcher.dispatch(fixture.request)
        let output = XcircuiteFlowCLICandidateVerificationOutput(
            dispatchResult: dispatch,
            evidenceArtifact: fixture.attestationArtifact
        )

        let decoded = try JSONDecoder().decode(
            XcircuiteFlowCLICandidateVerificationOutput.self,
            from: JSONEncoder().encode(output)
        )

        #expect(decoded == output)
        #expect(decoded.schemaVersion == 1)
        #expect(decoded.dispatchResult.evidenceBinding.commitReceipt
            == fixture.commitExecutionArtifact.reference)
    }

    @Test("registered FlowRuntime result binds exact candidate evidence")
    func bindsExactCandidateEvidence() async throws {
        let fixture = try VerificationDispatcherFixture()

        let result = try await fixture.dispatcher.dispatch(fixture.request)

        #expect(result.flowResult == fixture.flowResult)
        #expect(
            result.evidenceBinding.candidateRevision
                == fixture.candidateRevision
        )
        #expect(
            result.evidenceBinding.commitReceipt
                == fixture.commitExecutionArtifact.reference
        )
        let stageEvidence = try #require(
            result.evidenceBinding.stageEvidence.first
        )
        #expect(stageEvidence.stageID == fixture.stageID)
        #expect(stageEvidence.result == fixture.resultArtifact.reference)
        #expect(
            Set(stageEvidence.rawEvidence) == Set([
                fixture.rawEvidenceArtifact.reference,
                fixture.attestationArtifact.reference,
            ])
        )
    }

    @Test("attestation from another candidate revision is rejected")
    func rejectsAnotherCandidateRevision() async throws {
        let fixture = try VerificationDispatcherFixture(
            attestDifferentCandidate: true
        )

        do {
            _ = try await fixture.dispatcher.dispatch(fixture.request)
            Issue.record("Evidence from another candidate must be rejected.")
        } catch let error {
            #expect(
                error == .evidenceExtractionFailed(
                    stageID: fixture.stageID,
                    error: .candidateRevisionMismatch
                )
            )
        }
    }

    @Test("attestation bytes must match their content identity")
    func rejectsTamperedAttestationContent() async throws {
        let fixture = try VerificationDispatcherFixture(
            tamperAttestationContent: true
        )

        do {
            _ = try await fixture.dispatcher.dispatch(fixture.request)
            Issue.record("Tampered attestation content must be rejected.")
        } catch let error {
            guard case let .evidenceExtractionFailed(stageID, extractionError) = error,
                  case let .artifactVerificationFailed(verificationError)
                    = extractionError,
                  case .artifactDigestMismatch = verificationError else {
                Issue.record("Expected an attestation digest mismatch, received \(error).")
                return
            }
            #expect(stageID == fixture.stageID)
        }
    }

    @Test("FlowRuntime request must carry the exact candidate stage bindings")
    func rejectsMissingFlowStageInputBinding() async throws {
        let fixture = try VerificationDispatcherFixture()
        var flowRequest = fixture.request.flowRequest
        flowRequest.stageInputs = []
        let request = XcircuiteVerificationDispatchRequest(
            commitExecution: fixture.request.commitExecution,
            commitExecutionArtifact: fixture.request.commitExecutionArtifact,
            stageInputs: fixture.request.stageInputs,
            flowRequest: flowRequest,
            maximumArtifactByteCount: fixture.request.maximumArtifactByteCount
        )

        do {
            _ = try await fixture.dispatcher.dispatch(request)
            Issue.record("Missing exact FlowRuntime stage inputs must be rejected.")
        } catch let error {
            #expect(error == .flowStageInputMismatch(fixture.stageID))
        }
    }

    @Test("candidate context bytes must match their content identity")
    func rejectsTamperedCandidateContext() async throws {
        let fixture = try VerificationDispatcherFixture(
            tamperCandidateContext: true
        )

        do {
            _ = try await fixture.dispatcher.dispatch(fixture.request)
            Issue.record("Tampered candidate context must be rejected.")
        } catch let error {
            guard case let .stageContextArtifactInvalid(stageID, contextError) = error,
                  case let .artifactVerificationFailed(verificationError) = contextError,
                  case .artifactDigestMismatch = verificationError else {
                Issue.record("Expected a candidate-context digest mismatch, received \(error).")
                return
            }
            #expect(stageID == fixture.stageID)
        }
    }

    @Test("stage input builder persists the exact typed candidate context")
    func stageInputBuilderPersistsExactContext() async throws {
        let fixture = try VerificationDispatcherFixture()
        let root = FileManager.default.temporaryDirectory.appending(
            path: "candidate-stage-input-builder-\(UUID().uuidString)"
        )
        defer {
            do {
                try FileManager.default.removeItem(at: root)
            } catch {
                Issue.record("Failed to remove candidate context fixture: \(error)")
            }
        }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let requirement = try #require(
            fixture.request.commitExecution.verificationRequirements.first
        )
        let inputArtifacts = try #require(
            fixture.request.stageInputs.first
        ).artifacts

        let built = try await XcircuiteCandidateVerificationStageInputBuilder(
            persistence: store
        ).build(
            commitExecution: fixture.request.commitExecution,
            commitExecutionArtifact: fixture.request.commitExecutionArtifact,
            requirement: requirement,
            inputs: inputArtifacts.map {
                .artifact($0)
            },
            maximumArtifactByteCount: fixture.request.maximumArtifactByteCount
        )

        #expect(built.flowStageInputBinding.artifacts == [built.contextArtifact] + inputArtifacts)
        let retained = try JSONDecoder().decode(
            XcircuiteCandidateVerificationContext.self,
            from: await store.loadArtifactContent(for: built.contextArtifact)
        )
        #expect(retained == built.context)
        #expect(retained.candidateRevision == fixture.candidateRevision)
        #expect(retained.commitReceipt == fixture.commitExecutionArtifact.reference)
    }

    @Test("dispatcher evidence is retained by the exact run ledger")
    func persistsExactVerificationEvidence() async throws {
        let fixture = try VerificationDispatcherFixture()
        let result = try await fixture.dispatcher.dispatch(fixture.request)
        let root = FileManager.default.temporaryDirectory.appending(
            path: "verification-evidence-store-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer {
            do {
                try FileManager.default.removeItem(at: root)
            } catch {
                Issue.record("Failed to remove verification evidence fixture: \(error)")
            }
        }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        _ = try await prepareTestRun(
            runID: result.evidenceBinding.runID,
            store: store
        )
        let sourceBindings = [
            fixture.commitExecutionArtifact,
            fixture.resultArtifact,
            fixture.rawEvidenceArtifact,
            fixture.attestationArtifact,
        ]
        var retainedInputs: [FlowArtifactBinding] = []
        for sourceBinding in sourceBindings {
            let content = try #require(
                fixture.artifactContents[sourceBinding]
            )
            let retained = try await store.persistProjectArtifact(
                content: content,
                logicalID: sourceBinding.logicalID,
                relativePath: try ArtifactRelativePath(segments: [
                    XcircuiteWorkspaceLayout.directoryName,
                    "verification-evidence-inputs",
                    result.evidenceBinding.runID,
                    "\(sourceBinding.logicalID).json",
                ]),
                descriptor: sourceBinding.descriptor,
                producer: sourceBinding.producer,
                mode: .immutable
            )
            #expect(retained.reference == sourceBinding.reference)
            retainedInputs.append(retained)
        }
        _ = try await FlowRunLedgerCoordinator(persistence: store).register(
            runID: result.evidenceBinding.runID,
            artifacts: retainedInputs
        )

        let artifact = try await XcircuiteVerificationEvidenceStore(
            workspaceStore: store
        ).persist(
            result.evidenceBinding,
            commitExecutionArtifact: fixture.commitExecutionArtifact
        )

        let retained = try await store.readJSON(
            FlowCandidateEvidenceBinding.self,
            from: artifact
        )
        #expect(retained == result.evidenceBinding)
        let ledger = try await store.loadAttestedRunLedger(
            runID: result.evidenceBinding.runID
        )
        #expect(ledger.artifacts.contains(artifact))
        #expect(ledger.actions.last?.outputs == [artifact.reference])
        #expect(
            Set(ledger.actions.last?.inputs ?? [])
                == Set(sourceBindings.map(\.reference))
        )
    }

    @Test("evidence for another commit artifact is rejected before publication")
    func rejectsMismatchedCommitArtifactBeforePersistence() async throws {
        let fixture = try VerificationDispatcherFixture()
        let result = try await fixture.dispatcher.dispatch(fixture.request)
        let root = FileManager.default.temporaryDirectory.appending(
            path: "verification-evidence-mismatch-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer {
            do {
                try FileManager.default.removeItem(at: root)
            } catch {
                Issue.record("Failed to remove verification mismatch fixture: \(error)")
            }
        }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()

        await #expect(
            throws: XcircuiteVerificationEvidenceStoreError.self
        ) {
            _ = try await XcircuiteVerificationEvidenceStore(
                workspaceStore: store
            ).persist(
                result.evidenceBinding,
                commitExecutionArtifact: fixture.resultArtifact
            )
        }
        #expect(!(try await store.workspaceItemExists(at: ".xcircuite/runs")))
    }
}

private struct VerificationDispatcherFixture {
    static let evidenceType = "flow.candidate-stage-attestation.v1"

    let stageID = "logic.verify-candidate"
    let candidateRevision: DesignRevisionReference
    let commitExecutionArtifact: FlowArtifactBinding
    let resultArtifact: FlowArtifactBinding
    let rawEvidenceArtifact: FlowArtifactBinding
    let attestationArtifact: FlowArtifactBinding
    let artifactContents: [FlowArtifactBinding: Data]
    let flowResult: FlowRunResult
    let request: XcircuiteVerificationDispatchRequest
    let dispatcher: XcircuiteVerificationDispatcher

    init(
        attestDifferentCandidate: Bool = false,
        tamperAttestationContent: Bool = false,
        tamperCandidateContext: Bool = false
    ) throws {
        let runID = "candidate-verification-run"
        let databaseID = try DesignDatabaseID(high: 70, low: 1)
        let baseRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 70, low: 2)
        )
        let candidateRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 70, low: 3)
        )
        let otherCandidateRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 70, low: 4)
        )
        let dependencyRootDigest = try Self.digest(1)
        let semanticGraphDigest = try Self.digest(2)
        let resolutionEvidenceDigest = try Self.digest(3)
        let mutationPlanDigest = try Self.digest(4)
        let requestDigest = try Self.digest(5)
        let operationID = try DesignDatabaseOperationID(
            rawValue: "candidate-verification-commit"
        )
        let operation = DesignDatabaseOperationReference(
            databaseID: databaseID,
            authorizationSubjectScopeID: try DesignAuthorizationSubjectScopeID(
                high: 70,
                low: 5
            ),
            operationID: operationID
        )
        let scope = try XcircuiteDesignEditScope(
            targetMountID: XcircuiteDatabaseMountID(rawValue: "design"),
            databaseID: databaseID,
            baseRevision: baseRevision,
            dependencyRootDigest: dependencyRootDigest,
            semanticGraphDigest: semanticGraphDigest,
            resolutionEvidenceDigest: resolutionEvidenceDigest,
            operationID: operationID,
            budget: XcircuiteDesignEditBudget(
                maximumPayloadByteCount: 4_096,
                maximumPrimitiveMutationCount: 4,
                maximumValidationWorkUnitCount: 16
            )
        )
        let requirement = XcircuiteVerificationRequirement(
            requirementID: "logic-candidate-verification",
            kind: .flowStage,
            stageID: stageID,
            requiredEvidenceType: Self.evidenceType,
            canonicalResultLogicalID: "logic-verification-result",
            attestationLogicalID: "logic-verification-attestation"
        )
        let receipt = DesignCommitReceipt(
            operation: operation,
            requestDigest: requestDigest,
            planDigest: mutationPlanDigest,
            baseRevision: baseRevision,
            candidateRevision: candidateRevision,
            stateDigest: try Self.digest(6),
            changeSetDigest: try Self.digest(7),
            designSchemaBundleDigest: try Self.digest(8),
            dependencyRootDigest: dependencyRootDigest,
            semanticDependencyGraphDigest: semanticGraphDigest,
            facetRoots: [],
            outcomeDigest: try Self.digest(9)
        )
        let commitExecution = XcircuiteCandidateCommitExecution(
            runID: runID,
            candidatePlanID: "candidate-plan",
            operationKey: XcircuiteOperationKey(
                domainID: "logic-design",
                operationID: "logic.import-rtl"
            ),
            handlerVersion: "1",
            editScope: scope,
            mutationPlanDigest: mutationPlanDigest,
            requestDigest: requestDigest,
            commitResult: .committed(receipt),
            verificationRequirements: [requirement],
            reconciliationCheckCount: 0
        )

        var artifacts = try VerificationArtifactStore()
        let commitExecutionArtifact = try artifacts.store(
            logicalID: "candidate-commit-execution",
            value: commitExecution,
            role: .output,
            kind: .evidence
        )
        let candidateInputArtifact = try artifacts.store(
            logicalID: "candidate-rtl-input",
            data: Data(#"{"module":"Top"}"#.utf8),
            role: .input,
            kind: .rtl
        )
        let verificationContext = XcircuiteCandidateVerificationContext(
            runID: runID,
            stageID: stageID,
            evidenceType: Self.evidenceType,
            candidateRevision: candidateRevision,
            semanticGraphDigest: semanticGraphDigest,
            commitReceipt: commitExecutionArtifact.reference,
            inputDeclarations: [
                .artifact(candidateInputArtifact.reference),
            ],
            canonicalResultLogicalID: "logic-verification-result",
            attestationLogicalID: "logic-verification-attestation",
            maximumArtifactByteCount: 16 * 1_024 * 1_024
        )
        let contextArtifact = try artifacts.store(
            logicalID: try XcircuiteCandidateVerificationContext.logicalID(
                for: stageID
            ),
            value: verificationContext,
            role: .input,
            kind: .evidence
        )
        if tamperCandidateContext {
            try artifacts.tamperContent(for: contextArtifact)
        }
        let resultArtifact = try artifacts.store(
            logicalID: "logic-verification-result",
            data: Data(#"{"status":"passed"}"#.utf8),
            role: .output,
            kind: .report
        )
        let rawEvidenceArtifact = try artifacts.store(
            logicalID: "logic-verification-raw-evidence",
            data: Data(#"{"diagnostics":[]}"#.utf8),
            role: .output,
            kind: .evidence
        )
        let attestation = try FlowCandidateStageAttestation.contentAddressed(
            runID: runID,
            stageID: stageID,
            evidenceType: Self.evidenceType,
            candidateRevision: attestDifferentCandidate
                ? otherCandidateRevision
                : candidateRevision,
            semanticGraphDigest: semanticGraphDigest,
            commitReceipt: commitExecutionArtifact.reference,
            result: resultArtifact.reference,
            rawEvidence: [rawEvidenceArtifact.reference],
            inputArtifacts: [candidateInputArtifact.reference],
            status: .succeeded
        )
        let attestationArtifact = try artifacts.store(
            logicalID: "logic-verification-attestation",
            value: attestation,
            role: .output,
            kind: .evidence
        )
        if tamperAttestationContent {
            try artifacts.tamperContent(for: attestationArtifact)
        }
        let stageResult = FlowStageResult(
            stageID: stageID,
            status: .succeeded,
            artifacts: [
                resultArtifact,
                rawEvidenceArtifact,
                attestationArtifact,
            ]
        )
        let flowResult = try FlowRunResult(
            runID: runID,
            status: .succeeded,
            stages: [stageResult],
            provenance: try ExecutionProvenance(
                producer: ProducerIdentity(
                    kind: .engine,
                    identifier: "verification-dispatcher-test",
                    version: "1"
                ),
                inputs: [candidateInputArtifact.reference],
                inputDesignRevision: candidateRevision,
                outputDesignRevision: candidateRevision,
                startedAt: ExecutionTimestamp(secondsSinceUnixEpoch: 1_000),
                completedAt: ExecutionTimestamp(secondsSinceUnixEpoch: 1_001)
            )
        )
        let stageSpec = XcircuiteFlowStageExecutorSpec.logicElaboration(
            .init(
                stageID: stageID,
                sourceInput: .artifact(candidateInputArtifact),
                topDesignName: "Top"
            )
        )
        let registry = try XcircuiteOperationRegistry(
            registrations: [],
            stageRegistrations: [.init(spec: stageSpec)]
        )
        let runner = VerificationFlowRunner(
            operationRegistry: registry,
            expectedRunID: runID,
            result: flowResult
        )
        let reader = VerificationArtifactReader(contents: artifacts.contents)
        let extractorRegistry = try XcircuiteCandidateStageEvidenceExtractorRegistry(
            extractors: [
                XcircuiteCandidateAttestationStageEvidenceExtractor(
                    stageID: stageID,
                    evidenceType: Self.evidenceType,
                    canonicalResultLogicalID: resultArtifact.logicalID,
                    attestationLogicalID: attestationArtifact.logicalID
                ),
            ]
        )
        let flowRequest = FlowOperationRequest(
            workspaceID: try FlowWorkspaceID(rawValue: "verification-workspace"),
            runID: runID,
            intent: "Verify the exact candidate revision.",
            stages: [
                FlowStageDefinition(
                    stageID: stageID,
                    displayName: "Logic candidate verification"
                ),
            ],
            stageInputs: [
                FlowStageInputBinding(
                    stageID: stageID,
                    artifacts: [contextArtifact, candidateInputArtifact]
                ),
            ]
        )

        self.candidateRevision = candidateRevision
        self.commitExecutionArtifact = commitExecutionArtifact
        self.resultArtifact = resultArtifact
        self.rawEvidenceArtifact = rawEvidenceArtifact
        self.attestationArtifact = attestationArtifact
        self.artifactContents = artifacts.contents
        self.flowResult = flowResult
        self.request = XcircuiteVerificationDispatchRequest(
            commitExecution: commitExecution,
            commitExecutionArtifact: commitExecutionArtifact,
            stageInputs: [
                XcircuiteCandidateVerificationStageInput(
                    stageID: stageID,
                    context: verificationContext,
                    contextArtifact: contextArtifact,
                    inputs: [.artifact(candidateInputArtifact)]
                ),
            ],
            flowRequest: flowRequest
        )
        self.dispatcher = XcircuiteVerificationDispatcher(
            runner: runner,
            artifactReader: reader,
            extractorRegistry: extractorRegistry
        )
    }

    private static func digest(_ value: UInt8) throws -> ContentDigest {
        let byte = String(format: "%02x", value)
        return try ContentDigest(
            algorithm: .sha256,
            hexadecimalValue: String(repeating: byte, count: 32)
        )
    }
}

private struct VerificationFlowRunner: XcircuiteFlowRunning {
    let operationRegistry: XcircuiteOperationRegistry
    let expectedRunID: String
    let result: FlowRunResult

    func run(request: FlowOperationRequest) async throws -> FlowRunResult {
        guard request.runID == expectedRunID else {
            throw VerificationFlowRunnerError.unexpectedRunID(request.runID)
        }
        return result
    }
}

private enum VerificationFlowRunnerError: Error, Sendable {
    case unexpectedRunID(String)
}

private struct VerificationArtifactStore {
    private let rootID: ArtifactRootID
    private(set) var contents: [FlowArtifactBinding: Data] = [:]

    init() throws {
        rootID = try ArtifactRootID(rawValue: "verification-dispatcher-test")
    }

    mutating func store<Value: Encodable>(
        logicalID: String,
        value: Value,
        role: ArtifactRole,
        kind: ArtifactKind
    ) throws -> FlowArtifactBinding {
        try store(
            logicalID: logicalID,
            data: JSONEncoder().encode(value),
            role: role,
            kind: kind
        )
    }

    mutating func store(
        logicalID: String,
        data: Data,
        role: ArtifactRole,
        kind: ArtifactKind
    ) throws -> FlowArtifactBinding {
        let reference = try ArtifactReference(
            digest: SHA256ContentDigester().digest(data: data),
            byteCount: UInt64(data.count),
            descriptor: ArtifactDescriptor(
                role: role,
                kind: kind,
                format: .json
            )
        )
        let binding = try FlowArtifactBinding(
            logicalID: logicalID,
            reference: reference,
            availability: .local(
                artifactID: reference.id,
                rootID: rootID,
                relativePath: ArtifactRelativePath(segments: [
                    "verification",
                    "\(logicalID).json",
                ])
            )
        )
        contents[binding] = data
        return binding
    }

    mutating func tamperContent(
        for binding: FlowArtifactBinding
    ) throws {
        guard var data = contents[binding], let firstIndex = data.indices.first else {
            throw VerificationArtifactReaderError.missing(binding.logicalID)
        }
        data[firstIndex] ^= 1
        contents[binding] = data
    }
}

private struct VerificationArtifactReader: XcircuiteArtifactBindingReading {
    let contents: [FlowArtifactBinding: Data]

    func loadArtifactContent(
        for binding: FlowArtifactBinding
    ) async throws -> Data {
        guard let data = contents[binding] else {
            throw VerificationArtifactReaderError.missing(binding.logicalID)
        }
        return data
    }
}

private enum VerificationArtifactReaderError: Error, Sendable {
    case missing(String)
}
