import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import RTLVerificationCore
import Testing
@testable import Xcircuite

@Suite("Registered database candidate plan builder")
struct XcircuiteRegisteredCandidatePlanBuilderTests {
    @Test("executable planning action becomes a validated typed candidate")
    func buildsRegisteredCandidatePlan() throws {
        let fixture = try RegisteredCandidatePlanFixture()

        let plan = try fixture.builder.build(fixture.request)

        #expect(plan.operationKey == fixture.operationKey)
        #expect(plan.handlerVersion == fixture.registration.handlerVersion)
        #expect(plan.inputSchemaID == fixture.inputSchemaID)
        #expect(plan.mutationInputArtifact == fixture.mutationInput)
        #expect(plan.verificationRequirements == fixture.requiredVerification)
        #expect(plan.sourceProblemRef.artifactID == fixture.problemArtifact.reference.id.description)
    }

    @Test("registered stage-then-import action becomes a validated typed candidate")
    func buildsRegisteredStageThenImportCandidatePlan() throws {
        let fixture = try RegisteredCandidatePlanFixture(
            registrationKind: .stageThenImport
        )

        let plan = try fixture.builder.build(fixture.request)

        #expect(plan.operationKey == fixture.operationKey)
        #expect(plan.handlerVersion == fixture.registration.handlerVersion)
        #expect(plan.inputSchemaID == fixture.inputSchemaID)
        #expect(plan.verificationRequirements == fixture.requiredVerification)
        #expect(
            fixture.registry.stageThenImportRegistration(
                for: plan.operationKey
            ) != nil
        )
    }

    @Test("translator action cannot bypass the executable operation registry")
    func rejectsUnregisteredAction() throws {
        let fixture = try RegisteredCandidatePlanFixture(
            registryContainsRegistration: false
        )

        #expect(throws: XcircuiteRegisteredCandidatePlanBuilderError.self) {
            _ = try fixture.builder.build(fixture.request)
        }
    }

    @Test("validated typed candidate remains separately readable")
    func persistsTypedCandidatePlan() async throws {
        let fixture = try RegisteredCandidatePlanFixture()
        let root = FileManager.default.temporaryDirectory.appending(
            path: "registered-candidate-plan-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer {
            do {
                try FileManager.default.removeItem(at: root)
            } catch {
                Issue.record("Failed to remove candidate plan fixture: \(error)")
            }
        }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        _ = try await prepareTestRun(
            runID: fixture.problem.runID,
            store: store
        )
        let plan = try fixture.builder.build(fixture.request)

        let artifact = try await XcircuiteCandidatePlanArtifactStore(
            workspaceStore: store,
            operationRegistry: fixture.registry
        ).persist(plan)

        #expect(
            try await store.readJSON(
                XcircuiteCandidatePlan.self,
                from: artifact
            ) == plan
        )
    }
}

private struct RegisteredCandidatePlanFixture {
    enum RegistrationKind {
        case mutation
        case stageThenImport
    }

    let operationKey: XcircuiteOperationKey
    let registration: XcircuiteOperationRegistration
    let inputSchemaID: String
    let requiredVerification: [XcircuiteVerificationRequirement]
    let registry: XcircuiteOperationRegistry
    let problem: XcircuiteCircuitPlanningProblem
    let problemArtifact: FlowArtifactBinding
    let mutationInput: FlowArtifactBinding
    let request: XcircuiteRegisteredCandidatePlanBuildRequest
    let builder: XcircuiteRegisteredCandidatePlanBuilder

    init(
        registrationKind: RegistrationKind = .mutation,
        registryContainsRegistration: Bool = true
    ) throws {
        operationKey = switch registrationKind {
        case .mutation:
            XcircuiteOperationKey(
                domainID: "design-database-mutation",
                operationID: "canonical.replace.logic.rtl"
            )
        case .stageThenImport:
            XcircuiteOperationKey(
                domainID: "design-database-stage-import",
                operationID: "rtl.lint"
            )
        }
        let requirement = XcircuiteVerificationRequirement(
            requirementID: "logic-rtl-flow-verification",
            kind: .flowStage,
            stageID: "rtl.lint",
            requiredEvidenceType: "rtl-verification-result",
            canonicalResultLogicalID: "rtl-verification-result",
            attestationLogicalID: "rtl-candidate-attestation"
        )
        inputSchemaID = "canonical.lsi.logic-design.v3.logic.rtl"
        requiredVerification = [requirement]
        switch registrationKind {
        case .mutation:
            let mutation = XcircuiteMutationRegistration(
                domainID: operationKey.domainID,
                operationID: operationKey.operationID,
                handlerVersion: "3.0.0",
                handlerIdentity: "tests.logic.rtl",
                inputSchemaID: inputSchemaID,
                targetFacetIDs: [try DesignFacetID(rawValue: "logic.rtl")],
                requiredVerification: requiredVerification,
                compiler: RegisteredCandidateUninvokedCompiler(),
                proposer: RegisteredCandidateUninvokedProposer()
            )
            registration = mutation.registration
            registry = try XcircuiteOperationRegistry(
                registrations: [],
                mutationRegistrations: registryContainsRegistration
                    ? [mutation]
                    : []
            )
        case .stageThenImport:
            let stageThenImport = XcircuiteStageThenImportRegistration(
                domainID: operationKey.domainID,
                handlerVersion: "3.0.0",
                handlerIdentity: "tests.logic.rtl-stage-import",
                spec: .rtlVerification(.init(
                    analysis: .lint,
                    rtlInput: .path("inputs/rtl.sv"),
                    pdkInput: .path("inputs/pdk.json"),
                    topModuleName: "top"
                )),
                inputSchemaID: inputSchemaID,
                targetFacetIDs: [try DesignFacetID(rawValue: "logic.rtl")],
                requiredVerification: requiredVerification,
                importPlanner: RegisteredCandidateUninvokedImportPlanner(),
                proposer: RegisteredCandidateUninvokedProposer()
            )
            registration = stageThenImport.registration
            registry = try XcircuiteOperationRegistry(
                registrations: [],
                stageThenImportRegistrations: registryContainsRegistration
                    ? [stageThenImport]
                    : []
            )
        }
        let inputData = Data("canonical RTL".utf8)
        mutationInput = try Self.binding(
            logicalID: "canonical-rtl",
            content: inputData,
            path: "inputs/rtl.json",
            role: .input
        )
        let inputReference = XcircuitePlanningReference(
            refID: "canonical-rtl-input",
            kind: inputSchemaID,
            artifactID: mutationInput.reference.id.description
        )
        problem = XcircuiteCircuitPlanningProblem(
            problemID: "registered-candidate-problem",
            runID: "registered-candidate-run",
            sourceRefs: [inputReference],
            initialStateRefs: [],
            objectives: [
                XcircuitePlanningObjective(
                    objectiveID: "replace-rtl",
                    kind: "replace-facet",
                    domain: "logic",
                    priority: "high",
                    sourceRefIDs: [inputReference.refID],
                    target: "logic.rtl",
                    description: "Replace the exact RTL facet."
                ),
            ],
            constraints: [],
            actionDomainRefs: [operationKey.domainID],
            candidateActions: [
                XcircuitePlanningCandidateAction(
                    actionID: "replace-rtl-action",
                    domainID: operationKey.domainID,
                    operationID: operationKey.operationID,
                    maturity: .availableUnqualified,
                    reason: "Replace the retained RTL facet.",
                    sourceObjectiveIDs: ["replace-rtl"],
                    requiredInputRefs: [inputReference.refID],
                    verificationGates: [requirement.requirementID]
                ),
            ],
            costModel: XcircuitePlanningCostModel(
                strategy: "deterministic",
                terms: []
            ),
            verificationGates: [
                XcircuitePlanningVerificationGate(
                    gateID: requirement.requirementID,
                    required: true,
                    description: "Verify the exact candidate revision."
                ),
            ],
            resumeContract: XcircuitePlanningResumeContract(
                mode: "exact-stage-result",
                requiredArtifacts: ["rtl-verification-result"],
                blockedStates: ["missing-evidence"]
            )
        )
        problemArtifact = try Self.binding(
            logicalID: "planning-problem",
            content: JSONEncoder().encode(problem),
            path: "planning/problem.json",
            role: .output
        )
        let databaseID = try DesignDatabaseID(high: 401, low: 1)
        let scope = try XcircuiteDesignEditScope(
            targetMountID: XcircuiteDatabaseMountID(rawValue: "design"),
            databaseID: databaseID,
            baseRevision: DesignRevisionReference(
                databaseID: databaseID,
                revisionID: DesignRevisionID(high: 401, low: 2)
            ),
            dependencyRootDigest: try Self.digest("1"),
            semanticGraphDigest: try Self.digest("2"),
            resolutionEvidenceDigest: try Self.digest("3"),
            operationID: try DesignDatabaseOperationID(
                rawValue: "registered-candidate-commit"
            ),
            budget: XcircuiteDesignEditBudget(
                maximumPayloadByteCount: 4_096,
                maximumPrimitiveMutationCount: 16,
                maximumValidationWorkUnitCount: 128
            )
        )
        request = XcircuiteRegisteredCandidatePlanBuildRequest(
            planID: "registered-candidate-plan",
            planningProblem: problem,
            planningProblemArtifact: problemArtifact,
            selectedActionID: "replace-rtl-action",
            mutationInputArtifact: mutationInput,
            editScope: scope
        )
        builder = XcircuiteRegisteredCandidatePlanBuilder(
            operationRegistry: registry
        )
    }

    private static func binding(
        logicalID: String,
        content: Data,
        path: String,
        role: ArtifactRole
    ) throws -> FlowArtifactBinding {
        let reference = try ArtifactReference(
            digest: SHA256ContentDigester().digest(data: content),
            byteCount: UInt64(content.count),
            descriptor: ArtifactDescriptor(
                role: role,
                kind: .report,
                format: .json
            )
        )
        return try FlowArtifactBinding(
            logicalID: logicalID,
            reference: reference,
            availability: .local(
                artifactID: reference.id,
                rootID: ArtifactRootID(rawValue: "registered-candidate-root"),
                relativePath: ArtifactRelativePath(
                    segments: path.split(separator: "/").map(String.init)
                )
            )
        )
    }

    private static func digest(_ character: Character) throws -> ContentDigest {
        try ContentDigest(
            algorithm: .sha256,
            hexadecimalValue: String(repeating: character, count: 64)
        )
    }
}

private struct RegisteredCandidateUninvokedCompiler:
    XcircuiteMutationPlanCompiling
{
    func compileMutationPlan(
        _ request: XcircuiteMutationPlanCompilationRequest,
        baseSnapshot: DesignReadSnapshotView
    ) async throws -> DesignMutationPlan {
        _ = request
        _ = baseSnapshot
        throw RegisteredCandidateFixtureError.unexpectedInvocation
    }
}

private struct RegisteredCandidateUninvokedImportPlanner:
    XcircuiteDesignImportPlanning
{
    func compileImportMutationPlan(
        stageResult: FlowStageResult,
        request: XcircuiteMutationPlanCompilationRequest,
        baseSnapshot: DesignReadSnapshotView
    ) async throws -> DesignMutationPlan {
        _ = stageResult
        _ = request
        _ = baseSnapshot
        throw RegisteredCandidateFixtureError.unexpectedInvocation
    }
}

private struct RegisteredCandidateUninvokedProposer:
    XcircuiteCandidateActionProposalMaking
{
    func proposeCandidateActions(
        for draft: XcircuitePlanningProblemDraft,
        operation: XcircuiteOperationRegistration
    ) async throws -> [XcircuitePlanningCandidateAction] {
        _ = draft
        _ = operation
        throw RegisteredCandidateFixtureError.unexpectedInvocation
    }
}

private enum RegisteredCandidateFixtureError: Error, Sendable {
    case unexpectedInvocation
}
