import CircuiteFoundation
import CircuiteFoundationCrypto
import CircuiteFoundationFileSystem
import Database
import DesignDatabaseCore
import DesignDatabaseRuntime
import DesignFlowKernel
import Foundation
import LogicEngineCore
import LogicIR
import LogicDesignSerialization
import LogicEngineRuntime
import LogicKernelCore
import PDKCore
import ReleaseCore
import RTLVerificationCore
import TimingCore
import ToolQualification
import XcircuiteDatabaseProviders
@testable import Xcircuite

struct Sky130AgentLoopAcceptanceResult: Sendable {
    let mainRevision: DesignRevisionReference
    let candidateRevision: DesignRevisionReference
    let qualificationState: XcircuiteAgentLoopLineageQualificationState
    let operationReadiness: XcircuiteOperationReadinessState
    let candidateEntityCount: Int
    let verifiedStageCount: Int
    let dependencyEdgeCount: Int
    let dependencyArtifactCount: Int
    let lineageVerification: XcircuiteAgentLoopLineageVerification
    let operationRegistry: XcircuiteOperationRegistry
}

struct Sky130AgentLoopAcceptanceFixture {
    private let runID = "sky130A-open-reference-v1"
    private let decidedAt = Date(timeIntervalSince1970: 1_800_000_000)

    func run() async throws -> Sky130AgentLoopAcceptanceResult {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "sky130-agent-loop-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )

        let result: Sky130AgentLoopAcceptanceResult
        do {
            result = try await run(in: root)
        } catch {
            let primaryError = error
            do {
                try remove(root)
            } catch {
                throw Sky130AgentLoopAcceptanceError.temporaryWorkspaceCleanupFailed(
                    path: root.path(percentEncoded: false),
                    primary: String(describing: primaryError),
                    cleanup: String(describing: error)
                )
            }
            throw primaryError
        }
        do {
            try remove(root)
        } catch {
            throw Sky130AgentLoopAcceptanceError.temporaryWorkspaceCleanupFailed(
                path: root.path(percentEncoded: false),
                primary: nil,
                cleanup: String(describing: error)
            )
        }
        return result
    }

    private func run(
        in root: URL
    ) async throws -> Sky130AgentLoopAcceptanceResult {

        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: root)
        try await workspaceStore.createWorkspace()
        _ = try await prepareTestRun(runID: runID, store: workspaceStore)

        let inputs = try await persistInputs(using: workspaceStore)
        let flowSpec = makeFlowSpec()
        let operationKey = XcircuiteCanonicalMutationRegistrations.operationKey(
            for: try DesignFacetID(rawValue: "logic.rtl")
        )
        let preliminaryRegistry = try acceptanceOperationRegistry(
            baseRegistry: flowSpec.makeOperationRegistry(
                mutationInputReader: workspaceStore
            ),
            operationKey: operationKey,
            requirements: try acceptanceVerificationRequirements()
        )
        let flowRuntime = try makeAcceptanceRuntime(
            flowSpec: flowSpec,
            operationRegistry: preliminaryRegistry,
            workspaceStore: workspaceStore,
            projectRoot: root
        )
        guard let mutationRegistration = preliminaryRegistry.mutationRegistration(
            for: operationKey
        ) else {
            throw Sky130AgentLoopAcceptanceError.mutationRegistrationMissing
        }

        let planning = try await translateIntent(
            inputs: inputs,
            registration: mutationRegistration,
            registry: preliminaryRegistry,
            store: workspaceStore,
            root: root
        )
        let database = try await openDatabaseWorkspace(
            root: root,
            inputs: inputs
        )
        let dependencyArtifacts = try await XcircuiteWorkspaceDependencyArtifactStore(
            workspaceStore: workspaceStore
        ).persist(database.editContext, runID: runID)

        let candidatePlan = try XcircuiteRegisteredCandidatePlanBuilder(
            operationRegistry: preliminaryRegistry
        ).build(XcircuiteRegisteredCandidatePlanBuildRequest(
            planID: "sky130A-rtl-candidate-plan",
            planningProblem: planning.problem,
            planningProblemArtifact: planning.artifact,
            selectedActionID: planning.actionID,
            mutationInputArtifact: inputs.canonicalRTL,
            editScope: database.editContext.editScope
        ))
        let candidatePlanArtifact = try await XcircuiteCandidatePlanArtifactStore(
            workspaceStore: workspaceStore,
            operationRegistry: preliminaryRegistry
        ).persist(candidatePlan)

        let candidateMutation = try await XcircuiteCandidatePlanExecutor(
            operationRegistry: preliminaryRegistry
        ).execute(candidatePlan, using: database.handle)
        let candidateMutationArtifacts = try await XcircuiteCandidateMutationExecutionStore(
            workspaceStore: workspaceStore
        ).persist(candidateMutation)
        let candidateRevision = try candidateRevision(from: candidateMutation)
        guard try await database.handle.resolve(.named(.main))
                == database.editContext.editScope.baseRevision else {
            throw Sky130AgentLoopAcceptanceError.candidateChangedProtectedReference
        }
        let candidateEntityCount = try await verifyCandidateSnapshot(
            candidateRevision,
            using: database.handle
        )

        let verification = try await verifyCandidate(
            candidateMutation: candidateMutation,
            candidateMutationArtifacts: candidateMutationArtifacts,
            inputs: inputs,
            runtime: flowRuntime,
            store: workspaceStore
        )
        let approval = try await persistApproval(
            verification: verification,
            commitExecutionArtifact: candidateMutationArtifacts.commitExecution,
            designDiffArtifact: try requiredRevisionDiffArtifact(
                candidateMutationArtifacts
            ),
            store: workspaceStore
        )
        let promotion = try await promote(
            candidateMutation: candidateMutation,
            verification: verification,
            approval: approval,
            designDiffArtifact: try requiredRevisionDiffArtifact(
                candidateMutationArtifacts
            ),
            handle: database.handle,
            store: workspaceStore
        )
        let mainRevision = try await database.handle.resolve(.named(.main))
        guard mainRevision == candidateRevision else {
            throw Sky130AgentLoopAcceptanceError.promotionDidNotAdvanceMain
        }

        let retentionReceipt = try await retain(
            candidateRevision,
            evidenceDigest: verification.value.bindingDigest,
            using: database.handle
        )
        let qualification = try await qualifyRTLVerification(
            root: root,
            store: workspaceStore,
            pdkArtifact: inputs.pdk,
            stageIDs: Set(verification.value.stageEvidence.map(\.stageID))
        )
        let release = try await release(
            candidateMutation: candidateMutation,
            candidateMutationArtifacts: candidateMutationArtifacts,
            dependencyArtifacts: dependencyArtifacts,
            dependencyContentArtifacts: database.dependencyContentArtifacts,
            dependencyVerificationArtifacts: database
                .dependencyVerificationArtifacts,
            verification: verification,
            approval: approval,
            promotion: promotion,
            qualification: qualification,
            retentionReceipt: retentionReceipt,
            pdkArtifact: inputs.pdk,
            store: workspaceStore
        )
        let finalRegistry = try await behaviorallyVerifiedRegistry(
            baseRegistry: preliminaryRegistry,
            operationKey: operationKey,
            executionArtifacts: [
                candidateMutationArtifacts.commitExecution,
                try requiredRevisionDiffArtifact(candidateMutationArtifacts),
                verification.artifact,
                promotion.execution.artifact,
                release.artifact,
            ],
            store: workspaceStore
        )

        let lineage = try await DefaultXcircuiteAgentLoopLineageAssembler(
            workspaceStore: workspaceStore,
            operationRegistry: finalRegistry
        ).assembleAndPersist(XcircuiteAgentLoopLineageAssemblyInput(
            lineageID: "sky130A-open-reference-v1-lineage",
            resolvedEditContext: database.editContext,
            dependencyArtifacts: dependencyArtifacts,
            dependencyContentArtifacts: database.dependencyContentArtifacts,
            dependencyVerificationArtifacts: database
                .dependencyVerificationArtifacts,
            planningProblem: planning.problem,
            planningProblemArtifact: planning.artifact,
            candidatePlan: candidatePlan,
            candidatePlanArtifact: candidatePlanArtifact,
            candidateMutation: candidateMutation,
            candidateMutationArtifacts: candidateMutationArtifacts,
            verificationEvidence: verification.value,
            verificationEvidenceArtifact: verification.artifact,
            promotionDecision: promotion.decision,
            promotionAuthorization: promotion.authorization,
            promotionPolicyArtifacts: promotion.policyArtifacts,
            approvalArtifacts: [approval.artifact],
            releaseApprovalArtifacts: [release.approvalArtifact],
            verificationArtifacts: verification.retainedStageArtifacts,
            qualificationRecords: [qualification.recordArtifact],
            qualificationEvidenceArtifacts: qualification.supportingArtifacts,
            promotionExecution: promotion.execution,
            releaseBundle: release.value,
            releaseBundleArtifact: release.artifact
        ))
        let audited = try await XcircuiteAgentLoopLineageAuditor(
            operationRegistry: finalRegistry,
            reader: workspaceStore
        ).audit(lineageArtifact: lineage.artifact)

        guard await database.session.shutdown() == .closed else {
            throw Sky130AgentLoopAcceptanceError.workspaceShutdownFailed
        }
        _ = try await database.artifactAccessor.close().wait()
        return Sky130AgentLoopAcceptanceResult(
            mainRevision: mainRevision,
            candidateRevision: candidateRevision,
            qualificationState: audited.qualificationState,
            operationReadiness: finalRegistry.readiness(for: operationKey),
            candidateEntityCount: candidateEntityCount,
            verifiedStageCount: verification.value.stageEvidence.count,
            dependencyEdgeCount: database.editContext.dependencyGraph.edges.count,
            dependencyArtifactCount: database.editContext.resolutionEvidence
                .artifacts.count,
            lineageVerification: audited,
            operationRegistry: finalRegistry
        )
    }

    private func persistInputs(
        using store: XcircuiteWorkspaceStore
    ) async throws -> Inputs {
        let design = RTLDesign(
            topModuleName: "top",
            modules: [RTLModule(id: "module-top", name: "top")]
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let canonicalRTLData = try encoder.encode(design)
        let canonicalRTL = try await persistProjectArtifact(
            canonicalRTLData,
            logicalID: "sky130A-canonical-rtl",
            path: "inputs/canonical-rtl.json",
            kind: .rtl,
            format: .json,
            using: store
        )
        let rawRTL = try await persistProjectArtifact(
            Data("module top; endmodule\n".utf8),
            logicalID: "sky130A-system-verilog",
            path: "inputs/top.sv",
            kind: .rtl,
            format: .systemVerilog,
            using: store
        )
        let pdk = try await persistProjectArtifact(
            Data(#"{"pdkID":"sky130A","version":"open-reference-v1"}"#.utf8),
            logicalID: "sky130A-pdk-identity",
            path: "inputs/pdk.json",
            kind: .technology,
            format: .json,
            using: store
        )
        let pdkInterfaceEvidence = try await persistProjectArtifact(
            Data(#"{"interface":"sky130A-pdk-v1","verified":true}"#.utf8),
            logicalID: "sky130A-pdk-interface-evidence",
            path: "inputs/pdk-interface-evidence.json",
            kind: .evidence,
            format: .json,
            role: .output,
            using: store
        )
        guard let libraryURL = Bundle.module.url(
            forResource: "timing",
            withExtension: "lib",
            subdirectory: "Fixtures/LogicEngine"
        ) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let timingLibrary = try await persistProjectArtifact(
            Data(contentsOf: libraryURL),
            logicalID: "sample-inv-liberty",
            path: "inputs/sample-inv.lib",
            kind: .timingLibrary,
            format: .liberty,
            using: store
        )
        let synthesisRequest = LogicEngineRuntime.LogicSynthesisRequest(
            runID: runID,
            sources: [.init(logicalName: "top.sv", artifact: try rawRTL.logicArtifactBinding())],
            roots: ["top.sv"],
            top: "top",
            library: try timingLibrary.logicArtifactBinding(),
            limits: .init(
                kernelMaximums: Dictionary(uniqueKeysWithValues: LogicResource.allCases.map {
                    ($0.rawValue, UInt64(1_000_000_000))
                }),
                maximumInputBytes: 50_000_000,
                maximumOutputBytes: 10_000_000,
                timeoutNanoseconds: 10_000_000_000,
                maximumTokens: 10_000,
                maximumTableEntries: 500,
                maximumNesting: 64,
                maximumCutInputs: 3,
                maximumCellInputs: 4,
                maximumCutsPerNode: 8,
                firstLibraryEntityID: 100_000,
                firstMappedEntityID: 1_000_000
            )
        )
        let synthesisRequestArtifact = try await persistProjectArtifact(
            encoder.encode(synthesisRequest),
            logicalID: "sky130A-logic-synthesis-request",
            path: "inputs/logic-synthesis-request.json",
            kind: .request,
            format: .json,
            using: store
        )
        return Inputs(
            canonicalRTL: canonicalRTL,
            rawRTL: rawRTL,
            pdk: pdk,
            pdkInterfaceEvidence: pdkInterfaceEvidence,
            timingLibrary: timingLibrary,
            synthesisRequest: synthesisRequestArtifact
        )
    }

    private func makeFlowSpec() -> XcircuiteFlowRuntimeSpec {
        XcircuiteFlowRuntimeSpec(executors: [
            .rtlVerification(.init(
                analysis: .lint,
                rtlInput: .path("inputs/top.sv"),
                pdkInput: .path("inputs/pdk.json"),
                topModuleName: "top"
            )),
            .logicSynthesis(.init(
                requestPath: "inputs/logic-synthesis-request.json"
            )),
        ])
    }

    private func acceptanceVerificationRequirements() throws -> [
        XcircuiteVerificationRequirement
    ] {
        let contracts = try [
            XcircuiteCanonicalMutationVerificationContract.contracts(
                forFacetID: "logic.rtl"
            ),
            XcircuiteCanonicalMutationVerificationContract.contracts(
                forFacetID: "circuit.structural"
            ),
            XcircuiteCanonicalMutationVerificationContract.contracts(
                forFacetID: "layout.physical"
            ),
            XcircuiteCanonicalMutationVerificationContract.contracts(
                forFacetID: "parasitic.corner-bound"
            ),
            XcircuiteCanonicalMutationVerificationContract.contracts(
                forFacetID: "timing.design"
            ),
        ].flatMap { $0 }
        let requiredStageIDs: Set<String> = [
            "rtl.lint",
            "logic.synthesize",
            "simulation.core-spice",
            "drc.native",
            "signoff.lvs",
            "pex.extract",
            "timing.sta",
        ]
        var contractsByStageID: [
            String: XcircuiteCanonicalMutationVerificationContract
        ] = [:]
        for contract in contracts where requiredStageIDs.contains(contract.stageID) {
            if let existing = contractsByStageID[contract.stageID],
               existing != contract {
                throw Sky130AgentLoopAcceptanceError
                    .conflictingVerificationStageContract(contract.stageID)
            }
            contractsByStageID[contract.stageID] = contract
        }
        var flowRequirements = contractsByStageID.values
            .map { contract in
                XcircuiteVerificationRequirement(
                    requirementID: "open-reference-\(contract.stageID)-verification",
                    kind: .flowStage,
                    stageID: contract.stageID,
                    requiredEvidenceType: contract.evidenceType,
                    canonicalResultLogicalID: contract.canonicalResultLogicalID,
                    attestationLogicalID: contract.attestationLogicalID
                )
            }
        flowRequirements.append(contentsOf: [
            XcircuiteVerificationRequirement(
                requirementID: "open-reference-layout-command-verification",
                kind: .flowStage,
                stageID: "layout.command",
                requiredEvidenceType: "layout-command-evidence",
                canonicalResultLogicalID: "layout-command-result",
                attestationLogicalID: "layout.command-candidate-attestation"
            ),
            XcircuiteVerificationRequirement(
                requirementID: "open-reference-electrical-signoff-verification",
                kind: .flowStage,
                stageID: "electrical-signoff",
                requiredEvidenceType: "electrical-signoff-evidence",
                canonicalResultLogicalID: "electrical-signoff-result",
                attestationLogicalID: "electrical-signoff-candidate-attestation"
            ),
        ])
        return flowRequirements.sorted {
            ($0.stageID ?? "") < ($1.stageID ?? "")
        } + [
            XcircuiteVerificationRequirement(
                requirementID: "open-reference-human-review",
                kind: .review,
                requiredEvidenceType: "human-review"
            ),
            XcircuiteVerificationRequirement(
                requirementID: "open-reference-human-approval",
                kind: .approval,
                requiredEvidenceType: "human-approval"
            ),
        ]
    }

    private func acceptanceOperationRegistry(
        baseRegistry: XcircuiteOperationRegistry,
        operationKey: XcircuiteOperationKey,
        requirements: [XcircuiteVerificationRequirement]
    ) throws -> XcircuiteOperationRegistry {
        guard let original = baseRegistry.mutationRegistration(for: operationKey) else {
            throw Sky130AgentLoopAcceptanceError.mutationRegistrationMissing
        }
        let replacement = XcircuiteMutationRegistration(
            domainID: operationKey.domainID,
            operationID: operationKey.operationID,
            handlerVersion: "\(original.registration.handlerVersion)+open-reference-corpus-v1",
            handlerIdentity: "Xcircuite.OpenReferenceAcceptance+\(original.registration.handlerIdentity)",
            inputSchemaID: original.inputSchemaID,
            targetFacetIDs: original.targetFacetIDs,
            requiredVerification: requirements,
            compiler: original.compiler,
            proposer: XcircuiteCanonicalMutationActionProposer(
                operationKey: operationKey,
                inputSchemaID: original.inputSchemaID,
                verificationGateIDs: requirements.map(\.requirementID)
            )
        )
        let mutationRegistrations = baseRegistry.mutationRegistrations.map {
            $0.registration.key == operationKey ? replacement : $0
        }
        return try XcircuiteOperationRegistry(
            stageRegistrations: try Sky130AcceptanceStageRegistrationSupport
                .addingMissingRegistrations(
                    to: baseRegistry.stageRegistrations,
                    for: requirements
                ),
            mutationRegistrations: mutationRegistrations,
            stageThenImportRegistrations: baseRegistry.stageThenImportRegistrations,
            behavioralEvidence: baseRegistry.behavioralEvidence,
            productionQualifications: baseRegistry.productionQualifications,
            blockers: baseRegistry.blockers
        )
    }

    private func makeAcceptanceRuntime(
        flowSpec: XcircuiteFlowRuntimeSpec,
        operationRegistry: XcircuiteOperationRegistry,
        workspaceStore: XcircuiteWorkspaceStore,
        projectRoot: URL
    ) throws -> XcircuiteFlowRuntime {
        let productionExecutors = try flowSpec.executors.map {
            try $0.makeExecutor(
                projectRoot: projectRoot,
                toolchainProfile: flowSpec.toolchainProfile
            )
        }
        let productionStageIDs = Set(productionExecutors.map(\.stageID))
        let corpusExecutors = try acceptanceVerificationRequirements()
            .filter {
                $0.kind == .flowStage
                    && $0.stageID.map { !productionStageIDs.contains($0) } == true
            }
            .map { requirement in
                guard let stageID = requirement.stageID,
                      let canonicalResultLogicalID = requirement
                        .canonicalResultLogicalID else {
                    throw Sky130AgentLoopAcceptanceError
                        .flowVerificationRequirementMissing
                }
                return Sky130AcceptanceFlowStageExecutor(
                    stageID: stageID,
                    canonicalResultLogicalID: canonicalResultLogicalID
                )
            }
        return try XcircuiteFlowRuntime(
            toolRegistry: ToolRegistry(),
            healthResults: [:],
            executors: productionExecutors + corpusExecutors,
            operationRegistry: operationRegistry,
            workspaceStore: workspaceStore
        )
    }

    private func translateIntent(
        inputs: Inputs,
        registration: XcircuiteMutationRegistration,
        registry: XcircuiteOperationRegistry,
        store: XcircuiteWorkspaceStore,
        root: URL
    ) async throws -> Planning {
        let sourceReference = XcircuitePlanningReference(
            refID: "canonical-rtl-input",
            kind: registration.inputSchemaID,
            path: "inputs/canonical-rtl.json",
            artifactID: inputs.canonicalRTL.reference.id.description
        )
        let gates = registration.requiredVerification.map {
            XcircuitePlanningVerificationGate(
                gateID: $0.requirementID,
                required: true,
                description: "Retain exact \($0.requiredEvidenceType) evidence."
            )
        }
        let intent = XcircuiteDesignIntentArtifact(
            intentID: "sky130A-open-reference-v1-rtl-intent",
            sourceReferences: [sourceReference],
            initialStateReferences: [],
            objectives: [XcircuitePlanningObjective(
                objectiveID: "replace-canonical-rtl",
                kind: "replace-facet",
                domain: "logic",
                priority: "high",
                sourceRefIDs: [sourceReference.refID],
                target: "logic.rtl",
                description: "Publish the canonical RTL facet as one candidate revision."
            )],
            constraints: [],
            costModel: XcircuitePlanningCostModel(
                strategy: "deterministic-single-database",
                terms: []
            ),
            verificationGates: gates,
            resumeContract: XcircuitePlanningResumeContract(
                mode: "exact-stage-result",
                requiredArtifacts: registration.requiredVerification.map(
                    \.requiredEvidenceType
                ).sorted(),
                blockedStates: ["missing-evidence", "stale-revision"]
            )
        )
        let intentData = try JSONEncoder().encode(intent)
        let intentArtifact = try await persistProjectArtifact(
            intentData,
            logicalID: "sky130A-initial-design-intent",
            path: "inputs/design-intent.json",
            kind: .request,
            format: .json,
            using: store
        )
        let context = XcircuitePlanningTranslationContext(
            request: XcircuitePlanningProblemGenerationRequest(
                runID: runID,
                source: .initialDesignIntent
            ),
            summaryPath: "inputs/design-intent.json",
            summaryData: intentData,
            layoutPath: nil,
            technologyPath: nil,
            repairHintPath: nil,
            repairHintData: nil,
            metricReportData: nil,
            actionDomainPath: nil,
            summaryArtifact: intentArtifact
        )
        let draft = try await XcircuiteDesignIntentPlanningTranslator()
            .translate(context)
        let problem = try await XcircuiteCandidateActionProposer(
            operationRegistry: registry
        ).attachExecutableActions(to: draft)
        let matchingActions = problem.candidateActions.filter {
            $0.domainID == registration.registration.key.domainID
                && $0.operationID == registration.registration.key.operationID
        }
        guard matchingActions.count == 1, let action = matchingActions.first else {
            throw Sky130AgentLoopAcceptanceError.exactPlanningActionMissing
        }
        let artifact = try await XcircuitePlanningArtifactStore(
            workspaceStore: store,
            snapshotBuilder: XcircuiteActionDomainSnapshotBuilder(
                operationRegistry: registry
            )
        ).persistPlanningProblem(problem, runID: runID, projectRoot: root)
        return Planning(problem: problem, artifact: artifact, actionID: action.actionID)
    }

    private func openDatabaseWorkspace(
        root: URL,
        inputs: Inputs
    ) async throws -> DatabaseWorkspace {
        let registration = try XcircuiteDesignDatabaseRegistrationBuilder().build()
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(high: 701, low: 1)
        let locator = try DesignDatabaseLocator(
            namespace: "workspace",
            segments: ["acceptance", "sky130a-rtl"]
        )
        let databaseID = try DesignDatabaseID(high: 701, low: 2)
        let genesisRevisionID = DesignRevisionID(high: 701, low: 3)
        let createOperationID = try DesignDatabaseOperationID(
            rawValue: "create-sky130A-rtl-design"
        )
        let capabilities = try DesignCapabilitySet([])
        let genesisRequest = try DesignDatabaseRuntimeGenesisRequest(
            locator: locator,
            databaseID: databaseID,
            genesisRevisionID: genesisRevisionID,
            authorizationSubjectScopeID: subjectScopeID,
            operationID: createOperationID,
            declaredFeatureCapabilities: capabilities,
            initialSchemaBundle: registration.designSchemaBundle,
            registrationDigest: registration.registrationDigest
        )
        let containerProvider = try XcircuiteManagedLocalSQLiteContainerProvider(
            rootDirectory: root.appending(path: "databases", directoryHint: .isDirectory)
        )
        let grants = DesignDatabaseAuthorizationGrantSet([
            .read,
            .proposeCandidate,
            .promoteReference,
            .retain,
            .inspectOwnOperationOutcome,
        ])
        let authorizer = Sky130AcceptanceAuthorizer()
        let seedingProvider = DesignDatabaseRuntimeProvider(
            registration: registration,
            containerProvider: containerProvider,
            authorizationSubjectScopeID: subjectScopeID,
            creationRequestedAuthorization: grants,
            authorizer: authorizer
        )
        let seedHandle = try await seedingProvider.create(
            DesignDatabaseCreateRequest(
                locator: locator,
                databaseID: databaseID,
                genesisRevisionID: genesisRevisionID,
                operationID: createOperationID,
                initialSchemaBundle: registration.designSchemaBundle,
                declaredFeatureCapabilities: capabilities,
                requestDigest: genesisRequest.requestDigest
            )
        )
        let genesisRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: genesisRevisionID
        )
        let genesisSnapshot = try await seedHandle.openSnapshot(
            at: genesisRevision
        )
        let dependencyEntry = try DesignDependencyLockEntry(
            dependencyID: DesignDependencyID(rawValue: "sky130A-pdk"),
            semanticRole: "process-design-kit",
            target: .artifactContent(inputs.pdk.reference.id),
            interfaceDigest: try SHA256ContentDigester().digest(
                data: Data("sky130A-pdk-interface-v1".utf8)
            ),
            retentionContractIdentity: "not-required"
        )
        let dependencyLock = try DesignDependencyLock(
            entries: [dependencyEntry]
        )
        let dependencyRootDigest = try DesignDependencyLockDigest.root(
            dependencyLock,
            using: SHA256ContentDigester()
        )
        let semanticGraphDigest = try DesignSemanticDependencyGraphDigest.root(
            DesignSemanticDependencyGraphIdentity(
                nodes: [
                    DesignSemanticDependencyGraphIdentity.Node(
                        target: dependencyEntry.target
                    ),
                ],
                edges: [
                    DesignSemanticDependencyGraphIdentity.Edge(
                        source: .root,
                        dependency: dependencyEntry
                    ),
                ]
            ),
            using: SHA256ContentDigester()
        )
        let dependencyUpdate = try DesignDependencyLockUpdate(
            replacement: dependencyLock,
            dependencyRootDigest: dependencyRootDigest,
            semanticDependencyGraphDigest: semanticGraphDigest
        )
        let seedBudget = try DesignMutationPlanBudget(
            maximumSegmentCount: 1,
            maximumPayloadByteCount: 1,
            maximumPreparedWriteCount: 1,
            maximumValidationReadCount: 1
        )
        let seedPlanDigest = try DesignMutationPlanDigest.plan(
            databaseID: databaseID,
            baseRevision: genesisRevision,
            designSchemaBundleDigest: genesisSnapshot.designSchemaBundleDigest,
            dependencyRootDigest: genesisSnapshot.dependencyRootDigest,
            semanticDependencyGraphDigest: genesisSnapshot
                .semanticDependencyGraphDigest,
            sourceEvidenceDigest: inputs.pdk.reference.digest,
            budget: seedBudget,
            segments: [],
            dependencyLockUpdate: dependencyUpdate,
            using: SHA256ContentDigester()
        )
        let seedPlan = DesignMutationPlan(
            databaseID: databaseID,
            baseRevision: genesisRevision,
            designSchemaBundleDigest: genesisSnapshot.designSchemaBundleDigest,
            dependencyRootDigest: genesisSnapshot.dependencyRootDigest,
            semanticDependencyGraphDigest: genesisSnapshot
                .semanticDependencyGraphDigest,
            sourceEvidenceDigest: inputs.pdk.reference.digest,
            budget: seedBudget,
            segments: [],
            planDigest: seedPlanDigest,
            dependencyLockUpdate: dependencyUpdate
        )
        guard await genesisSnapshot.close() == .closed else {
            throw Sky130AgentLoopAcceptanceError.databaseSeedShutdownFailed
        }
        let dependencyOperationID = try DesignDatabaseOperationID(
            rawValue: "seed-sky130A-pdk-dependency"
        )
        let dependencySubmission = DesignCommitSubmission(
            operationID: dependencyOperationID,
            plan: seedPlan,
            requestDigest: try DesignMutationPlanDigest.request(
                operationID: dependencyOperationID,
                planDigest: seedPlanDigest,
                using: SHA256ContentDigester()
            )
        )
        let dependencyRevision: DesignRevisionReference
        switch try await seedHandle.submit(dependencySubmission) {
        case .committed(let receipt):
            dependencyRevision = receipt.candidateRevision
        case .rejected(let rejection):
            throw Sky130AgentLoopAcceptanceError.dependencySeedCommitFailed(
                String(describing: rejection)
            )
        case .outcomeUnknown:
            throw Sky130AgentLoopAcceptanceError.dependencySeedCommitFailed(
                "outcome unknown"
            )
        }
        let seedPromotionOperationID = try DesignDatabaseOperationID(
            rawValue: "promote-sky130A-pdk-dependency"
        )
        let seedPromotionDigest = try DesignReferenceUpdateDigest.request(
            operationID: seedPromotionOperationID,
            name: .main,
            expectedGeneration: 1,
            expectedRevision: genesisRevision,
            desiredRevision: dependencyRevision,
            using: SHA256ContentDigester()
        )
        switch try await seedHandle.compareAndSetReference(
            DesignReferenceUpdateRequest(
                operationID: seedPromotionOperationID,
                name: .main,
                expectedGeneration: 1,
                expectedRevision: genesisRevision,
                desiredRevision: dependencyRevision,
                requestDigest: seedPromotionDigest
            )
        ) {
        case .applied(let receipt):
            guard receipt.currentRevision == dependencyRevision else {
                throw Sky130AgentLoopAcceptanceError
                    .dependencySeedPromotionFailed("revision mismatch")
            }
        case .rejected(let rejection):
            throw Sky130AgentLoopAcceptanceError.dependencySeedPromotionFailed(
                String(describing: rejection)
            )
        case .outcomeUnknown:
            throw Sky130AgentLoopAcceptanceError.dependencySeedPromotionFailed(
                "outcome unknown"
            )
        }
        guard await seedHandle.close() == .closed,
              await seedingProvider.close() == .closed else {
            throw Sky130AgentLoopAcceptanceError.databaseSeedShutdownFailed
        }

        let profileID = try XcircuiteDatabaseProviderProfileID(
            rawValue: "managed-local-sqlite"
        )
        guard case .local(_, let artifactRootID, _) = inputs.pdk.availability else {
            throw Sky130AgentLoopAcceptanceError.dependencyArtifactNotLocal
        }
        let artifactAccessor = try ArtifactRootCapability(
            rootID: artifactRootID,
            directoryURL: root,
            digester: SHA256ContentDigester()
        )
        let runtime = try XcircuiteWorkspaceRuntime(
            providerRegistry: XcircuiteDatabaseProviderRegistry([
                XcircuiteDatabaseProviderBinding(
                    profileID: profileID,
                    containerProvider: containerProvider
                ),
            ]),
            authorizationSubjectScopeID: subjectScopeID,
            authorizer: authorizer,
            artifactAccessor: artifactAccessor,
            interfaceVerifier: Sky130AcceptanceInterfaceVerifier(
                artifactID: inputs.pdk.reference.id,
                evidenceReference: inputs.pdkInterfaceEvidence.reference
            )
        )
        let mountID = try XcircuiteDatabaseMountID(rawValue: "active-design")
        let mount = try XcircuiteDesignDatabaseMount(
            mountID: mountID,
            alias: XcircuiteDatabaseMountAlias(rawValue: "sky130A-rtl"),
            providerProfileID: profileID,
            availabilityReference: XcircuiteDesignDatabaseAvailabilityReference(
                namespace: locator.namespace,
                segments: locator.segments
            ),
            expectedDatabaseID: databaseID,
            requestedAuthorization: grants,
            requiredFeatureCapabilities: [],
            necessity: .required,
            cachePolicy: .providerOnly
        )
        let manifest = XcircuiteProjectManifest(
            identity: FlowProjectIdentity(
                projectID: "sky130A-open-reference-v1",
                displayName: "sky130A Open Reference",
                topDesignName: "top"
            ),
            databaseMounts: [mount],
            files: [inputs.pdk]
        )
        let session = try await runtime.open(manifest: manifest)
        let handle = try await session.handle(for: mountID)
        let baseRevision = try await handle.resolve(.named(.main))
        let editContext = try await session.resolveEditContext(
            targetMountID: mountID,
            baseRevision: baseRevision,
            operationID: DesignDatabaseOperationID(
                rawValue: "sky130A-rtl-candidate-commit"
            ),
            editBudget: XcircuiteDesignEditBudget(
                maximumPayloadByteCount: 1_048_576,
                maximumPrimitiveMutationCount: 1_024,
                maximumValidationWorkUnitCount: 16_384
            ),
            resolutionBudget: XcircuiteDependencyResolutionBudget(),
            resolvedAt: Date(timeIntervalSince1970: 1_799_999_000)
        )
        return DatabaseWorkspace(
            session: session,
            handle: handle,
            editContext: editContext,
            dependencyContentArtifacts: [inputs.pdk],
            dependencyVerificationArtifacts: [inputs.pdkInterfaceEvidence],
            artifactAccessor: artifactAccessor
        )
    }

    private func candidateRevision(
        from mutation: XcircuiteCandidateMutationExecution
    ) throws -> DesignRevisionReference {
        guard case .committed(let receipt) = mutation.commitExecution.commitResult else {
            throw Sky130AgentLoopAcceptanceError.candidateCommitDidNotSucceed
        }
        return receipt.candidateRevision
    }

    private func verifyCandidateSnapshot(
        _ revision: DesignRevisionReference,
        using handle: any DesignDatabaseHandle
    ) async throws -> Int {
        let snapshot = try await handle.openSnapshot(at: revision)
        do {
            guard snapshot.facetRoots.contains(where: {
                $0.facetID.rawValue == "logic.rtl"
            }) else {
                throw Sky130AgentLoopAcceptanceError.rtlFacetMissing
            }
            let budget = try DesignQueryBudget(
                maximumResultCount: 1_024,
                maximumNodeFetchCount: 1_024,
                maximumEncodedReadByteCount: 4_194_304,
                maximumDecodedByteCount: 4_194_304,
                maximumOutputByteCount: 4_194_304,
                maximumWorkCount: 16_384
            )
            let page = try await snapshot.query(DesignQueryRequest(
                family: .entity,
                maximumPageResultCount: 1_024,
                budget: budget
            ))
            guard !page.rows.isEmpty else {
                throw Sky130AgentLoopAcceptanceError.rtlEntityProjectionMissing
            }
            _ = await snapshot.close()
            return page.rows.count
        } catch {
            _ = await snapshot.close()
            throw error
        }
    }

    private func verifyCandidate(
        candidateMutation: XcircuiteCandidateMutationExecution,
        candidateMutationArtifacts: XcircuiteCandidateMutationExecutionArtifacts,
        inputs: Inputs,
        runtime: XcircuiteFlowRuntime,
        store: XcircuiteWorkspaceStore
    ) async throws -> Verification {
        let requirements = candidateMutation.commitExecution
            .verificationRequirements
            .filter { $0.kind == .flowStage }
            .sorted {
                ($0.stageID ?? "") < ($1.stageID ?? "")
            }
        guard !requirements.isEmpty else {
            throw Sky130AgentLoopAcceptanceError.flowVerificationRequirementMissing
        }
        var stageInputs: [XcircuiteCandidateVerificationStageInput] = []
        stageInputs.reserveCapacity(requirements.count)
        for requirement in requirements {
            guard let stageID = requirement.stageID else {
                throw Sky130AgentLoopAcceptanceError
                    .flowVerificationRequirementMissing
            }
            let artifacts: [FlowArtifactBinding]
            switch stageID {
            case "rtl.lint":
                artifacts = [inputs.rawRTL, inputs.pdk]
            case "logic.synthesize":
                artifacts = [
                    inputs.synthesisRequest,
                    inputs.rawRTL,
                    inputs.timingLibrary,
                    inputs.pdk,
                ]
            case "simulation.core-spice",
                 "layout.command",
                 "drc.native",
                 "signoff.lvs",
                 "pex.extract",
                 "timing.sta",
                 "electrical-signoff":
                artifacts = [inputs.canonicalRTL, inputs.pdk]
            default:
                throw Sky130AgentLoopAcceptanceError
                    .unsupportedVerificationStage(stageID)
            }
            stageInputs.append(
                try await XcircuiteCandidateVerificationStageInputBuilder(
                    persistence: store
                ).build(
                    commitExecution: candidateMutation.commitExecution,
                    commitExecutionArtifact: candidateMutationArtifacts.commitExecution,
                    requirement: requirement,
                    inputs: artifacts.map {
                        .artifact($0)
                    },
                    maximumArtifactByteCount: 16 * 1_024 * 1_024
                )
            )
        }
        let request = FlowOperationRequest(
            workspaceID: try FlowWorkspaceID(rawValue: "sky130A-open-reference-v1"),
            runID: runID,
            intent: "Verify the exact canonical RTL candidate revision.",
            actor: FlowRunActor(kind: .agent, identifier: "acceptance-agent"),
            stages: stageInputs.map {
                FlowStageDefinition(
                    stageID: $0.stageID,
                    displayName: "Candidate verification: \($0.stageID)"
                )
            },
            stageInputs: stageInputs.map(\.flowStageInputBinding),
            allowExistingRun: true
        )
        let dispatched: XcircuiteVerificationDispatchResult
        do {
            dispatched = try await XcircuiteVerificationDispatcher(
                runner: runtime,
                artifactReader: store
            ).dispatch(XcircuiteVerificationDispatchRequest(
                commitExecution: candidateMutation.commitExecution,
                commitExecutionArtifact: candidateMutationArtifacts.commitExecution,
                stageInputs: stageInputs,
                flowRequest: request
            ))
        } catch let error as XcircuiteVerificationDispatcherError {
            guard case .flowRunDidNotSucceed = error else {
                throw error
            }
            let ledger = try await store.loadRunLedger(runID: runID)
            throw Sky130AgentLoopAcceptanceError.verificationFlowFailed(
                ledger.stages.map { stage in
                    let diagnostics = stage.diagnostics.map {
                        "\($0.code):\($0.message)"
                    }.joined(separator: ",")
                    return "\(stage.stageID)=\(stage.status.rawValue)[\(diagnostics)]"
                }
            )
        }
        let artifact = try await XcircuiteVerificationEvidenceStore(
            workspaceStore: store
        ).persist(
            dispatched.evidenceBinding,
            commitExecutionArtifact: candidateMutationArtifacts.commitExecution
        )
        let expectedReferences = Set(
            dispatched.evidenceBinding.stageEvidence.flatMap {
                [$0.result] + $0.rawEvidence
            }
        )
        let retained = dispatched.flowResult.stages
            .flatMap(\.artifacts)
            .filter { expectedReferences.contains($0.reference) }
        guard Set(retained.map(\.reference)) == expectedReferences else {
            throw Sky130AgentLoopAcceptanceError.verificationArtifactSetIncomplete
        }
        return Verification(
            value: dispatched.evidenceBinding,
            artifact: artifact,
            retainedStageArtifacts: retained
        )
    }

    private func persistApproval(
        verification: Verification,
        commitExecutionArtifact: FlowArtifactBinding,
        designDiffArtifact: FlowArtifactBinding,
        store: XcircuiteWorkspaceStore
    ) async throws -> Approval {
        let value = FlowApprovalRecord(
            runID: runID,
            stageID: "candidate-promotion-review",
            verdict: .approved,
            reviewer: "sky130A-human-reviewer",
            reviewerKind: .human,
            createdAt: decidedAt.addingTimeInterval(-60),
            evidence: FlowApprovalEvidenceBinding(
                plan: commitExecutionArtifact,
                stageResult: verification.artifact,
                designDiff: designDiffArtifact
            )
        )
        let artifact = try await Sky130AcceptanceApprovalSupport.persist(
            value,
            commitExecutionArtifact: commitExecutionArtifact,
            reviewedStageArtifact: verification.artifact,
            designDiffArtifact: designDiffArtifact,
            using: store
        )
        return Approval(value: value, artifact: artifact)
    }

    private func promote(
        candidateMutation: XcircuiteCandidateMutationExecution,
        verification: Verification,
        approval: Approval,
        designDiffArtifact: FlowArtifactBinding,
        handle: any DesignDatabaseHandle,
        store: XcircuiteWorkspaceStore
    ) async throws -> Promotion {
        let request = FlowCandidatePromotionRequest(
            evidenceBinding: verification.value,
            evidenceBindingArtifact: verification.artifact,
            designDiffArtifact: designDiffArtifact,
            approvalArtifacts: [approval.artifact],
            targetReferenceName: "main",
            expectedGeneration: 2,
            expectedRevision: candidateMutation.commitExecution.editScope.baseRevision
        )
        let authorizer = DefaultFlowCandidatePromotionAuthorizer(
            reader: store,
            policy: try FlowCandidatePromotionPolicy(
                policyID: "sky130A-candidate-promotion",
                policyVersion: "1",
                requiredStageIDs: Set(verification.value.stageEvidence.map(\.stageID)),
                approvalStageID: approval.value.stageID
            ),
            currentDate: { decidedAt }
        )
        let decision = try await authorizer.decidePromotion(request)
        let authorization = try await authorizer.issuePromotionAuthorization(
            for: decision,
            request: request
        )
        let policyArtifacts = try await XcircuiteCandidatePromotionPolicyArtifactStore(
            workspaceStore: store
        ).persist(
            decision: decision,
            authorization: authorization,
            request: request,
            at: decidedAt
        )
        let execution = try await XcircuiteCandidatePromotionExecutor(
            handle: handle,
            ledger: store
        ).promote(
            authorization: authorization,
            decision: decision,
            request: request,
            operationID: DesignDatabaseOperationID(
                rawValue: "sky130A-promote-main"
            ),
            currentTime: decidedAt
        )
        return Promotion(
            decision: decision,
            authorization: authorization,
            policyArtifacts: policyArtifacts,
            execution: execution
        )
    }

    private func retain(
        _ revision: DesignRevisionReference,
        evidenceDigest: ContentDigest,
        using handle: any DesignDatabaseHandle
    ) async throws -> DesignRevisionRetentionReceipt {
        let operationID = try DesignDatabaseOperationID(
            rawValue: "sky130A-release-retention"
        )
        let claimID = try DesignRevisionRetentionID(
            rawValue: "sky130A-open-reference-v1-release"
        )
        let reason = try DesignRevisionRetentionReason(rawValue: "release")
        let requestDigest = try DesignRevisionRetentionDigest.retainingRequest(
            operationID: operationID,
            claimID: claimID,
            revision: revision,
            reason: reason,
            evidenceDigest: evidenceDigest,
            using: SHA256ContentDigester()
        )
        let submission = try await handle.retain(DesignRevisionRetentionRequest(
            operationID: operationID,
            claimID: claimID,
            revision: revision,
            reason: reason,
            evidenceDigest: evidenceDigest,
            requestDigest: requestDigest
        ))
        switch submission {
        case .applied(let receipt):
            return receipt
        case .rejected(let rejection):
            throw Sky130AgentLoopAcceptanceError.retentionRejected(
                String(describing: rejection.reason)
            )
        case .outcomeUnknown(let unknown):
            let status = try await handle.retentionStatus(
                operation: unknown.operation,
                requestDigest: unknown.requestDigest
            )
            guard case .applied(let receipt) = status else {
                throw Sky130AgentLoopAcceptanceError.retentionOutcomeUnresolved
            }
            return receipt
        }
    }

    private func qualifyRTLVerification(
        root: URL,
        store: XcircuiteWorkspaceStore,
        pdkArtifact: FlowArtifactBinding,
        stageIDs: Set<String>
    ) async throws -> Qualification {
        let descriptor = ToolDescriptor(
            toolID: "native-rtl-verification",
            displayName: "Native RTL verification",
            kind: .rtlVerification,
            version: "1",
            capabilities: stageIDs.sorted().map {
                ToolCapability(
                    operationID: $0,
                    inputFormats: [.systemVerilog, .json],
                    outputFormats: [.json]
                )
            },
            trustProfile: ToolTrustProfile(level: .unknown),
            environment: ToolEnvironment(platform: "test")
        )
        _ = try await QualifiedToolFixtures.qualificationRecord(
            for: descriptor,
            level: .corpusChecked,
            projectRoot: root
        )
        let toolIdentity = try await persistProjectArtifact(
            Data("native-rtl-verification-v1\n".utf8),
            logicalID: "native-rtl-verification-identity",
            path: "qualification/agent-loop/native-rtl-verification.identity",
            kind: .other,
            format: .raw,
            using: store
        )
        let processProfile = try await persistProjectArtifact(
            Data("sky130A-open-reference-v1\n".utf8),
            logicalID: "sky130A-process-profile-identity",
            path: "qualification/agent-loop/process-profile.identity",
            kind: .technology,
            format: .text,
            using: store
        )
        let ruleDeck = try await persistProjectArtifact(
            Data("sky130A-rtl-behavioral-profile\n".utf8),
            logicalID: "sky130A-rtl-profile-deck-identity",
            path: "qualification/agent-loop/profile-deck.identity",
            kind: .ruleDeck,
            format: .text,
            using: store
        )
        let oracleIdentity = try await persistProjectArtifact(
            Data("sky130A-rtl-corpus-oracle-v1\n".utf8),
            logicalID: "sky130A-rtl-corpus-oracle-identity",
            path: "qualification/agent-loop/rtl-corpus-oracle.identity",
            kind: .other,
            format: .raw,
            using: store
        )
        let manifest = try await store.loadManifest()
        let artifacts = manifest.files.filter {
            $0.path.hasPrefix("qualification/test-fixtures/native-rtl-verification")
        }
        guard let record = artifacts.first(where: {
            $0.logicalID == "native-rtl-verification-qualification-record"
        }) else {
            throw Sky130AgentLoopAcceptanceError.qualificationRecordMissing
        }
        let scope = ToolQualificationScope(
            implementationID: descriptor.toolID,
            toolVersion: descriptor.version,
            binaryDigest: toolIdentity.reference.digest.hexadecimalValue,
            algorithmVersion: "native-rtl-lint-v1",
            processProfileID: "sky130A-open-reference-v1",
            processProfileDigest: processProfile.reference.digest.hexadecimalValue,
            deckDigest: ruleDeck.reference.digest.hexadecimalValue,
            pdkID: "sky130A",
            pdkDigest: pdkArtifact.reference.digest.hexadecimalValue,
            oracle: ToolOracleQualificationScope(
                implementationID: "sky130A-rtl-corpus-oracle",
                version: "1",
                binaryDigest: oracleIdentity.reference.digest.hexadecimalValue
            )
        )
        guard scope.isCompleteForProduction else {
            throw Sky130AgentLoopAcceptanceError.qualificationScopeInvalid
        }
        return Qualification(
            recordArtifact: record,
            supportingArtifacts: artifacts.filter { $0 != record } + [
                toolIdentity,
                processProfile,
                ruleDeck,
                oracleIdentity,
            ],
            scope: scope
        )
    }

    private func release(
        candidateMutation: XcircuiteCandidateMutationExecution,
        candidateMutationArtifacts: XcircuiteCandidateMutationExecutionArtifacts,
        dependencyArtifacts: XcircuiteWorkspaceDependencyArtifacts,
        dependencyContentArtifacts: [FlowArtifactBinding],
        dependencyVerificationArtifacts: [FlowArtifactBinding],
        verification: Verification,
        approval: Approval,
        promotion: Promotion,
        qualification: Qualification,
        retentionReceipt: DesignRevisionRetentionReceipt,
        pdkArtifact: FlowArtifactBinding,
        store: XcircuiteWorkspaceStore
    ) async throws -> Release {
        let candidateRevision = try candidateRevision(from: candidateMutation)
        guard case .committed(let commitReceipt) = candidateMutation
            .commitExecution.commitResult else {
            throw Sky130AgentLoopAcceptanceError.candidateCommitDidNotSucceed
        }
        let signoffBundle = SignoffBundle(
            bundleID: "sky130A-open-reference-v1-rtl-signoff",
            profileID: "sky130A-rtl-behavioral",
            designDigest: commitReceipt.stateDigest.hexadecimalValue,
            pdkDigest: pdkArtifact.reference.digest.hexadecimalValue,
            finalLayoutDigest: commitReceipt.stateDigest.hexadecimalValue,
            axisResults: ReleaseSignoffAxis.allCases.map { axis in
                if axis == .rtlLint {
                    return SignoffAxisResult(
                        axis: axis,
                        disposition: .passed,
                        evidenceIDs: ["rtl-lint-evidence"],
                        reason: "The retained RTL lint stage passed for the exact candidate revision."
                    )
                }
                return SignoffAxisResult(
                    axis: axis,
                    disposition: .profileApprovedNotApplicable,
                    reason: "The narrow behavioral RTL profile does not claim this production signoff axis."
                )
            },
            waivers: [],
            evidenceRecords: [],
            evidenceArtifacts: [verification.artifact.reference],
            toolQualificationScopes: [qualification.scope],
            evidenceDigest: verification.value.bindingDigest.hexadecimalValue,
            issuedAt: decidedAt
        )
        guard signoffBundle.isReleaseReady else {
            throw Sky130AgentLoopAcceptanceError.signoffBundleNotReady
        }
        let signoffData = try signoffBundle.canonicalData()
        let signoffFlowArtifact = try await Sky130AcceptanceApprovalSupport.persistSignoffBundle(
            signoffData,
            logicalID: "sky130A-signoff-bundle",
            runID: runID,
            inputArtifacts: [
                verification.artifact,
                promotion.execution.artifact,
            ],
            createdAt: decidedAt.addingTimeInterval(30),
            using: store
        )
        let signoffReference = try SignoffBundleReference(
            artifact: ReleaseArtifactBinding(
                logicalID: signoffFlowArtifact.logicalID,
                reference: signoffFlowArtifact.reference,
                availability: signoffFlowArtifact.availability
            ),
            designDigest: signoffBundle.designDigest,
            pdkDigest: signoffBundle.pdkDigest,
            finalLayoutDigest: signoffBundle.finalLayoutDigest
        )
        let designDiffArtifact = try requiredRevisionDiffArtifact(
            candidateMutationArtifacts
        )
        let reviewedStageData = try JSONEncoder().encode(FlowStageResult(
            stageID: "release-signoff-review",
            status: .succeeded,
            artifacts: [signoffFlowArtifact]
        ))
        let reviewedDescriptor = ArtifactDescriptor(role: .output, kind: .report, format: .json)
        let reviewedReference = try ArtifactReference(
            digest: SHA256ContentDigester().digest(data: reviewedStageData),
            byteCount: UInt64(reviewedStageData.count), descriptor: reviewedDescriptor)
        let reviewedLogicalID = "release-reviewed-stage-result"
        let reviewedLedger = try await store.appendActionArtifact(
            content: reviewedStageData,
            logicalID: reviewedLogicalID,
            relativePath: ArtifactRelativePath(segments: [".xcircuite", "runs", runID,
                "release", "reviewed-stage-result.json"]),
            descriptor: reviewedDescriptor,
            producer: signoffFlowArtifact.producer,
            action: FlowRunActionRecord(
                actionID: "release-reviewed-stage-" + reviewedReference.digest.hexadecimalValue,
                runID: runID, stageID: "release-signoff-review",
                actor: .init(kind: .system, identifier: "release-signoff"),
                actionKind: "release.retainReviewedStageResult", status: .succeeded,
                inputs: [signoffFlowArtifact.reference], outputs: [reviewedReference],
                createdAt: decidedAt.addingTimeInterval(45)
            )
        )
        guard let reviewedStageArtifact = reviewedLedger.artifacts.first(where: {
            $0.logicalID == reviewedLogicalID && $0.reference == reviewedReference
        }) else {
            throw XcircuiteRuntimeError.invalidConfiguration("Release reviewed stage snapshot was not retained.")
        }
        let releaseApproval = FlowApprovalRecord(
            runID: runID,
            stageID: "release-signoff-review",
            verdict: .approved,
            reviewer: "sky130A-release-reviewer",
            reviewerKind: .human,
            createdAt: decidedAt.addingTimeInterval(60),
            evidence: FlowApprovalEvidenceBinding(
                plan: candidateMutationArtifacts.commitExecution,
                stageResult: reviewedStageArtifact,
                designDiff: designDiffArtifact
            )
        )
        let releaseApprovalArtifact = try await Sky130AcceptanceApprovalSupport.persist(
            releaseApproval,
            commitExecutionArtifact: candidateMutationArtifacts.commitExecution,
            reviewedStageArtifact: reviewedStageArtifact,
            designDiffArtifact: designDiffArtifact,
            using: store
        )
        let additional = Set(
            [
                dependencyArtifacts.graph,
                dependencyArtifacts.resolutionEvidence,
                candidateMutationArtifacts.mutationPlan,
                candidateMutationArtifacts.commitExecution,
                designDiffArtifact,
                verification.artifact,
                promotion.policyArtifacts.decision,
                promotion.policyArtifacts.authorization,
                promotion.execution.artifact,
                approval.artifact,
                pdkArtifact,
            ]
                + dependencyContentArtifacts
                + dependencyVerificationArtifacts
                + verification.retainedStageArtifacts
                + qualification.supportingArtifacts
        ).map(\.reference.id)
        let value = try DefaultReleaseExactBundleBuilder().build(
            ReleaseExactBundleBuildRequest(
                rootRevision: candidateRevision,
                reviewedStageResultData: reviewedStageData,
                databaseRevisions: [ReleaseDatabaseRevisionBinding(
                    databaseRole: "design",
                    revision: candidateRevision
                )],
                semanticDependencyGraphDigest: candidateMutation
                    .commitExecution.editScope.semanticGraphDigest,
                signoffBundle: signoffBundle,
                signoffBundleReference: signoffReference,
                approval: releaseApproval,
                approvalArtifacts: [releaseApprovalArtifact],
                toolQualificationRequests: [],
                qualificationRecordArtifacts: [qualification.recordArtifact],
                additionalContentIdentities: additional,
                retentionReceipts: [retentionReceipt]
            )
        )
        let artifact = try await XcircuiteReleaseExactBundleStore(
            workspaceStore: store
        ).persist(value, runID: runID)
        return Release(
            value: value,
            artifact: artifact,
            approvalArtifact: releaseApprovalArtifact
        )
    }

    private func requiredRevisionDiffArtifact(
        _ artifacts: XcircuiteCandidateMutationExecutionArtifacts
    ) throws -> FlowArtifactBinding {
        guard let revisionDiff = artifacts.revisionDiff else {
            throw Sky130AgentLoopAcceptanceError.candidateRevisionDiffMissing
        }
        return revisionDiff
    }

    private func behaviorallyVerifiedRegistry(
        baseRegistry: XcircuiteOperationRegistry,
        operationKey: XcircuiteOperationKey,
        executionArtifacts: [FlowArtifactBinding],
        store: XcircuiteWorkspaceStore
    ) async throws -> XcircuiteOperationRegistry {
        guard let registration = baseRegistry.registration(for: operationKey) else {
            throw Sky130AgentLoopAcceptanceError.mutationRegistrationMissing
        }
        let evidence = XcircuiteOperationBehavioralEvidence(
            operationKey: operationKey,
            handlerVersion: registration.handlerVersion,
            handlerIdentity: registration.handlerIdentity,
            suiteID: runID,
            executionID: "\(runID)-planning-to-release",
            outcome: .passed,
            executedAt: decidedAt,
            executionEvidence: executionArtifacts
        )
        let evidenceArtifact = try await XcircuiteOperationReadinessEvidenceStore(
            workspaceStore: store
        ).persistBehavioralEvidence(evidence, runID: runID)
        let verified = try await XcircuiteOperationReadinessEvidenceVerifier(
            reader: store
        ).verifyBehavioralEvidence(
            evidenceArtifact,
            for: registration,
            maximumArtifactByteCount: 16 * 1_024 * 1_024
        )
        return try XcircuiteOperationRegistry(
            stageRegistrations: baseRegistry.stageRegistrations,
            mutationRegistrations: baseRegistry.mutationRegistrations,
            stageThenImportRegistrations: baseRegistry
                .stageThenImportRegistrations,
            behavioralEvidence: baseRegistry.behavioralEvidence + [verified],
            productionQualifications: baseRegistry.productionQualifications,
            blockers: baseRegistry.blockers
        )
    }

    private func persistProjectArtifact(
        _ content: Data,
        logicalID: String,
        path: String,
        kind: ArtifactKind,
        format: ArtifactFormat,
        role: ArtifactRole = .input,
        using store: XcircuiteWorkspaceStore
    ) async throws -> FlowArtifactBinding {
        try await store.persistProjectArtifact(
            content: content,
            logicalID: logicalID,
            relativePath: ArtifactRelativePath(
                segments: path.split(separator: "/").map(String.init)
            ),
            descriptor: ArtifactDescriptor(
                role: role,
                kind: kind,
                format: format
            ),
            mode: .immutable
        )
    }

    private func remove(_ root: URL) throws {
        guard FileManager.default.fileExists(
            atPath: root.path(percentEncoded: false)
        ) else { return }
        try FileManager.default.removeItem(at: root)
    }
}

private struct Inputs {
    let canonicalRTL: FlowArtifactBinding
    let rawRTL: FlowArtifactBinding
    let pdk: FlowArtifactBinding
    let pdkInterfaceEvidence: FlowArtifactBinding
    let timingLibrary: FlowArtifactBinding
    let synthesisRequest: FlowArtifactBinding
}

private struct Planning {
    let problem: XcircuiteCircuitPlanningProblem
    let artifact: FlowArtifactBinding
    let actionID: String
}

private struct DatabaseWorkspace {
    let session: XcircuiteWorkspaceSession
    let handle: any DesignDatabaseHandle
    let editContext: XcircuiteResolvedDesignEditContext
    let dependencyContentArtifacts: [FlowArtifactBinding]
    let dependencyVerificationArtifacts: [FlowArtifactBinding]
    let artifactAccessor: ArtifactRootCapability
}

private struct Sky130AcceptanceInterfaceVerifier:
    XcircuiteDependencyInterfaceVerifying
{
    let artifactID: ArtifactID
    let evidenceReference: ArtifactReference

    func verify(
        _ request: XcircuiteDependencyInterfaceVerificationRequest
    ) async throws -> XcircuiteDependencyInterfaceVerificationReceipt {
        guard case .artifact(let reference, let receipt) = request.resolvedTarget,
              case .artifactContent(let targetArtifactID) = request.target,
              targetArtifactID == artifactID,
              reference.id == artifactID,
              receipt.observedArtifactID == artifactID else {
            throw Sky130AgentLoopAcceptanceError
                .dependencyInterfaceVerificationMismatch
        }
        return XcircuiteDependencyInterfaceVerificationReceipt(
            target: request.target,
            interfaceDigest: request.expectedInterfaceDigest,
            verifierIdentity: "sky130A-pdk-interface-verifier",
            evidenceReference: evidenceReference
        )
    }
}

private struct Verification {
    let value: FlowCandidateEvidenceBinding
    let artifact: FlowArtifactBinding
    let retainedStageArtifacts: [FlowArtifactBinding]
}

private struct Approval {
    let value: FlowApprovalRecord
    let artifact: FlowArtifactBinding
}

private struct Promotion {
    let decision: FlowCandidatePromotionDecision
    let authorization: FlowCandidatePromotionAuthorization
    let policyArtifacts: XcircuiteCandidatePromotionPolicyArtifacts
    let execution: XcircuiteCandidatePromotionExecution
}

private struct Qualification {
    let recordArtifact: FlowArtifactBinding
    let supportingArtifacts: [FlowArtifactBinding]
    let scope: ToolQualificationScope
}

private struct Release {
    let value: ReleaseExactBundle
    let artifact: FlowArtifactBinding
    let approvalArtifact: FlowArtifactBinding
}

struct Sky130AcceptanceFlowStageExecutor: FlowStageExecutor {
    let stageID: String
    let canonicalResultLogicalID: String
    let toolID = "sky130-open-reference-corpus"

    func execute(
        stage: FlowStageDefinition,
        context: FlowExecutionContext
    ) async throws -> FlowStageResult {
        guard stage.stageID == stageID else {
            throw Sky130AgentLoopAcceptanceError.unsupportedVerificationStage(
                stage.stageID
            )
        }
        let verificationContextLogicalID = try XcircuiteCandidateVerificationContext
            .logicalID(for: stageID)
        let consumedInputs = context.stageInputArtifacts.filter {
            $0.logicalID != verificationContextLogicalID
        }
        try await XcircuiteCandidateStageInputConsumer()
            .recordConsumptionIfRequired(
                of: consumedInputs.map(\.reference),
                stageID: stageID,
                context: context
            )
        let result = try await context.persistJSONArtifact(
            Sky130AcceptanceStageResult(
                schemaVersion: 1,
                stageID: stageID,
                status: "passed",
                inputArtifacts: consumedInputs.map(\.reference)
            ),
            artifactID: canonicalResultLogicalID,
            stageID: stageID,
            fileName: "acceptance-result.json",
            kind: .report,
            mode: .immutable
        )
        return FlowStageResult(
            stageID: stageID,
            status: .succeeded,
            gates: [
                FlowGateResult(
                    gateID: "sky130-open-reference-corpus",
                    status: .passed
                ),
            ],
            artifacts: [result]
        )
    }
}

private struct Sky130AcceptanceStageResult: Sendable, Hashable, Codable {
    let schemaVersion: Int
    let stageID: String
    let status: String
    let inputArtifacts: [ArtifactReference]
}

private struct Sky130AcceptanceAuthorizer: DesignDatabaseAuthorizing {
    func authorizeRequestedGrants(
        _ requestedGrants: DesignDatabaseAuthorizationGrantSet,
        for subjectScopeID: DesignAuthorizationSubjectScopeID
    ) async throws(DesignDatabaseError) -> DesignDatabaseAuthorizationGrantSet {
        _ = subjectScopeID
        try requireUnprivilegedContext()
        return requestedGrants
    }

    func authorize(
        _ grant: DesignDatabaseAuthorizationGrant,
        for subjectScopeID: DesignAuthorizationSubjectScopeID
    ) async throws(DesignDatabaseError) {
        _ = grant
        _ = subjectScopeID
        try requireUnprivilegedContext()
    }

    private func requireUnprivilegedContext() throws(DesignDatabaseError) {
        guard RequestAuthorization.context.principal?.roles.contains(
            DesignDatabaseRuntimeStorageSecurity.administratorRole
        ) != true else {
            throw .corruption(
                "The sky130 public authorizer inherited the internal Runtime storage role."
            )
        }
    }
}

private enum Sky130AgentLoopAcceptanceError: Error {
    case mutationRegistrationMissing
    case exactPlanningActionMissing
    case databaseSeedShutdownFailed
    case dependencySeedCommitFailed(String)
    case dependencySeedPromotionFailed(String)
    case dependencyArtifactNotLocal
    case dependencyInterfaceVerificationMismatch
    case candidateCommitDidNotSucceed
    case candidateRevisionDiffMissing
    case candidateChangedProtectedReference
    case rtlFacetMissing
    case rtlEntityProjectionMissing
    case flowVerificationRequirementMissing
    case conflictingVerificationStageContract(String)
    case unsupportedVerificationStage(String)
    case verificationFlowFailed([String])
    case verificationArtifactSetIncomplete
    case promotionDidNotAdvanceMain
    case retentionRejected(String)
    case retentionOutcomeUnresolved
    case qualificationRecordMissing
    case qualificationScopeInvalid
    case signoffBundleNotReady
    case workspaceShutdownFailed
    case temporaryWorkspaceCleanupFailed(path: String, primary: String?, cleanup: String)
}
