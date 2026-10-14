import CircuiteFoundation
import CircuiteFoundationCrypto
import CircuiteFoundationFileSystem
import CircuiteFoundationFoundation
import Database
import DesignDatabaseCore
import DesignDatabaseRuntime
import DesignFlowKernel
import DFTCore
import DFTDesignDatabaseRuntimeAdapter
import DFTDesignDatabaseSchema
import Foundation
import LayoutCore
import LayoutDesignDatabaseRuntimeAdapter
import LayoutDesignDatabaseSchema
import LogicDesignDatabaseSchema
import LogicIR
import LogicDesignSerialization
import ParasiticDesignDatabaseRuntimeAdapter
import ParasiticDesignDatabaseSchema
import PDKCore
import PDKDesignDatabaseSchema
import PDKStandardViews
import PEXCore
import PhysicalDesignCore
import PhysicalDesignDatabaseRuntimeAdapter
import PhysicalDesignDatabaseSchema
import ReleaseCore
import Testing
import StandardCellLibraryDesignDatabaseSchema
import TimingCore
import TimingDesignDatabaseRuntimeAdapter
import TimingDesignDatabaseSchema
import ToolQualification
import XcircuiteDatabaseProviders
@testable import Xcircuite

struct Sky130DFTAgentLoopAcceptanceResult: Sendable {
    let baseRevision: DesignRevisionReference
    let candidateRevision: DesignRevisionReference
    let protectedRevisionBeforePromotion: DesignRevisionReference
    let mainRevision: DesignRevisionReference
    let targetFacetID: DesignFacetID
    let importStageID: String
    let verifiedStageIDs: Set<String>
    let importEvidenceBridgeRetained: Bool
    let qualificationState: XcircuiteAgentLoopLineageQualificationState
    let lineageVerification: XcircuiteAgentLoopLineageVerification
    let operationRegistry: XcircuiteOperationRegistry
}

struct Sky130DFTAgentLoopAcceptanceFixture {
    private let runID = "sky130A-open-reference-dft-v1"
    private let sourceRunID = "sky130A-open-reference-dft-v1-scan-source"
    private let decidedAt = Date(timeIntervalSince1970: 1_800_000_120)

    func run() async throws -> Sky130DFTAgentLoopAcceptanceResult {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "sky130-dft-database-candidate-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        do {
            let result = try await run(in: root)
            try remove(root)
            return result
        } catch {
            let primary = error
            do {
                try remove(root)
            } catch {
                throw Sky130DFTDatabaseCandidateError.cleanupFailed(
                    primary: String(describing: primary),
                    cleanup: String(describing: error)
                )
            }
            throw primary
        }
    }

    func runCanonicalDomainDatabaseRoundTrips() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "sky130-canonical-domain-lineage-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        let database = try await makeDatabase(root: root)
        do {
            try await runCanonicalDomainDatabaseRoundTrips(
                using: database.handle
            )
            guard await database.handle.close() == .closed,
                  await database.provider.close() == .closed else {
                throw Sky130DFTDatabaseCandidateError.databaseShutdownFailed
            }
            try remove(root)
        } catch {
            _ = await database.handle.close()
            _ = await database.provider.close()
            let primary = error
            do {
                try remove(root)
            } catch {
                throw Sky130DFTDatabaseCandidateError.cleanupFailed(
                    primary: String(describing: primary),
                    cleanup: String(describing: error)
                )
            }
            throw primary
        }
    }

    private func runCanonicalDomainDatabaseRoundTrips(
        using handle: any DesignDatabaseHandle
    ) async throws {
        let pdk = try makePDKState()
        let seeded = try await seedPrerequisiteFacets(using: handle)
        var base = seeded.revision
        var generation = seeded.referenceGeneration

        let pdkRoot = try await facetRoot(
            PDKDatabaseFacet.process.designFacetID,
            at: base,
            using: handle
        )
        let layout = try makeLayoutState(
            pdk: pdk,
            revision: base,
            pdkRoot: pdkRoot
        )
        base = try await commitAndPromote(
            try await plan(at: base, using: handle) { snapshot in
                try LayoutDatabaseMutationPlanCompiler().compile(
                    layout,
                    segmentID: DesignMutationPlanSegmentID(
                        rawValue: "canonical-layout"
                    ),
                    databaseID: handle.databaseID,
                    baseRevision: base,
                    designSchemaBundleDigest: snapshot.designSchemaBundleDigest,
                    dependencyRootDigest: snapshot.dependencyRootDigest,
                    semanticDependencyGraphDigest: snapshot.semanticDependencyGraphDigest,
                    sourceEvidenceDigest: try dftDigest("canonical-layout")
                )
            },
            operationName: "commit-canonical-layout",
            expectedGeneration: generation,
            using: handle
        )
        generation += 1

        let physical = try await makePhysicalState(
            revision: base,
            handle: handle
        )
        base = try await commitAndPromote(
            try await plan(at: base, using: handle) { snapshot in
                try PhysicalDatabaseMutationPlanCompiler().compile(
                    physical,
                    segmentID: DesignMutationPlanSegmentID(
                        rawValue: "canonical-physical"
                    ),
                    databaseID: handle.databaseID,
                    baseRevision: base,
                    designSchemaBundleDigest: snapshot.designSchemaBundleDigest,
                    dependencyRootDigest: snapshot.dependencyRootDigest,
                    semanticDependencyGraphDigest: snapshot.semanticDependencyGraphDigest,
                    sourceEvidenceDigest: try dftDigest("canonical-physical")
                )
            },
            operationName: "commit-canonical-physical",
            expectedGeneration: generation,
            using: handle
        )
        generation += 1

        let parasitics = try await makeParasiticState(
            revision: base,
            handle: handle
        )
        base = try await commitAndPromote(
            try await plan(at: base, using: handle) { snapshot in
                try ParasiticDatabaseMutationPlanCompiler().compile(
                    parasitics,
                    segmentID: DesignMutationPlanSegmentID(
                        rawValue: "canonical-parasitics"
                    ),
                    databaseID: handle.databaseID,
                    baseRevision: base,
                    designSchemaBundleDigest: snapshot.designSchemaBundleDigest,
                    dependencyRootDigest: snapshot.dependencyRootDigest,
                    semanticDependencyGraphDigest: snapshot.semanticDependencyGraphDigest,
                    sourceEvidenceDigest: try dftDigest("canonical-parasitics")
                )
            },
            operationName: "commit-canonical-parasitics",
            expectedGeneration: generation,
            using: handle
        )
        generation += 1

        let timing = try await makeTimingState(
            revision: base,
            handle: handle
        )
        base = try await commitAndPromote(
            try await plan(at: base, using: handle) { snapshot in
                try TimingDatabaseMutationPlanCompiler().compile(
                    timing,
                    segmentID: DesignMutationPlanSegmentID(
                        rawValue: "canonical-timing"
                    ),
                    databaseID: handle.databaseID,
                    baseRevision: base,
                    designSchemaBundleDigest: snapshot.designSchemaBundleDigest,
                    dependencyRootDigest: snapshot.dependencyRootDigest,
                    semanticDependencyGraphDigest: snapshot.semanticDependencyGraphDigest,
                    sourceEvidenceDigest: try dftDigest("canonical-timing")
                )
            },
            operationName: "commit-canonical-timing",
            expectedGeneration: generation,
            using: handle
        )
        generation += 1

        let dft = try await makeBoundDFTState(
            revision: base,
            handle: handle
        )
        base = try await commitAndPromote(
            try await plan(at: base, using: handle) { snapshot in
                try DFTDatabaseMutationPlanCompiler().compile(
                    dft,
                    segmentID: DesignMutationPlanSegmentID(
                        rawValue: "canonical-dft"
                    ),
                    databaseID: handle.databaseID,
                    baseRevision: base,
                    designSchemaBundleDigest: snapshot.designSchemaBundleDigest,
                    dependencyRootDigest: snapshot.dependencyRootDigest,
                    semanticDependencyGraphDigest: snapshot.semanticDependencyGraphDigest,
                    sourceEvidenceDigest: try dftDigest("canonical-dft")
                )
            },
            operationName: "commit-canonical-dft",
            expectedGeneration: generation,
            using: handle
        )

        let snapshot = try await handle.openSnapshot(at: base)
        do {
            let observedLayout = try await LayoutDesignDatabaseSnapshotReader()
                .readState(from: snapshot, budget: LayoutDatabaseReadBudget())
            let observedPhysical = try await PhysicalDesignDatabaseSnapshotReader()
                .readState(from: snapshot, budget: PhysicalDatabaseReadBudget())
            let observedParasitics = try await ParasiticDesignDatabaseSnapshotReader()
                .readState(from: snapshot, budget: ParasiticDatabaseReadBudget())
            let observedTiming = try await TimingDesignDatabaseSnapshotReader()
                .readState(from: snapshot, budget: TimingDatabaseReadBudget())
            let observedDFT = try await DFTDesignDatabaseSnapshotReader()
                .readState(from: snapshot, budget: DFTDatabaseReadBudget())
            guard observedLayout.layout == layout,
                  observedLayout.invalidation == nil,
                  observedPhysical.physical == physical,
                  observedPhysical.invalidation == nil,
                  observedParasitics.parasitics == parasitics,
                  observedParasitics.invalidation == nil,
                  observedTiming.timing == timing,
                  observedTiming.invalidation == nil,
                  observedDFT.dft == dft,
                  observedDFT.invalidation == nil else {
                throw Sky130DFTDatabaseCandidateError
                    .canonicalDomainReadbackMismatch
            }
            guard await snapshot.close() == .closed else {
                throw Sky130DFTDatabaseCandidateError.snapshotShutdownFailed
            }
        } catch {
            _ = await snapshot.close()
            throw error
        }
    }

    private func run(
        in root: URL
    ) async throws -> Sky130DFTAgentLoopAcceptanceResult {
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        _ = try await prepareTestRun(runID: runID, store: store)
        _ = try await prepareTestRun(runID: sourceRunID, store: store)

        let seedingDatabase = try await makeDatabase(root: root)
        let seeded = try await seedPrerequisiteFacets(
            using: seedingDatabase.handle
        )
        let importInput = try await makeImportInput(
            seeded: seeded,
            store: store
        )
        let retainedStageResult = try await retainImportStageResult(
            input: importInput,
            store: store
        )
        let requirements = try verificationRequirements()
        let registration = try stageImportRegistration(
            requirements: requirements,
            inputReader: store
        )
        let database = try await openDatabaseWorkspace(
            seedingDatabase: seedingDatabase,
            expectedBaseRevision: seeded.revision,
            importContext: importInput.context,
            root: root
        )
        let registry = try XcircuiteOperationRegistry(
            stageRegistrations: try Sky130AcceptanceStageRegistrationSupport
                .addingMissingRegistrations(
                    to: [],
                    for: requirements
                ),
            stageThenImportRegistrations: [registration]
        )
        let planning = try await translateIntent(
            input: importInput.context,
            registration: registration,
            registry: registry,
            store: store,
            root: root
        )
        let resolvedEditContext = database.editContext
        let dependencyArtifacts = try await XcircuiteWorkspaceDependencyArtifactStore(
            workspaceStore: store
        ).persist(resolvedEditContext, runID: runID)
        let plan = try XcircuiteRegisteredCandidatePlanBuilder(
            operationRegistry: registry
        ).build(XcircuiteRegisteredCandidatePlanBuildRequest(
            planID: "sky130A-dft-candidate-plan",
            planningProblem: planning.problem,
            planningProblemArtifact: planning.artifact,
            selectedActionID: planning.actionID,
            mutationInputArtifact: importInput.context,
            editScope: resolvedEditContext.editScope
        ))
        let planArtifact = try await XcircuiteCandidatePlanArtifactStore(
            workspaceStore: store,
            operationRegistry: registry
        ).persist(plan)
        let execution = try await XcircuiteCandidatePlanExecutor(
            operationRegistry: registry
        ).execute(
            plan,
            importing: retainedStageResult,
            using: database.handle
        )
        let executionArtifacts = try await XcircuiteCandidateMutationExecutionStore(
            workspaceStore: store
        ).persist(execution)
        guard case .committed(let receipt) = execution.commitExecution.commitResult else {
            throw Sky130DFTDatabaseCandidateError.candidateNotCommitted
        }
        let targetFacetID = try DFTDatabaseFacet.design.designFacetID
        try await requireDFTFacet(
            targetFacetID,
            revision: receipt.candidateRevision,
            using: database.handle
        )
        let verification = try await verifyCandidate(
            execution: execution,
            executionArtifact: executionArtifacts.commitExecution,
            inputs: [
                importInput.context,
                importInput.source,
                importInput.result,
            ],
            requirements: requirements,
            registry: registry,
            store: store
        )
        let protectedRevisionBeforePromotion = try await database.handle.resolve(
            .named(.main)
        )
        guard protectedRevisionBeforePromotion == seeded.revision else {
            throw Sky130DFTDatabaseCandidateError.candidateChangedProtectedReference
        }
        let revisionDiffArtifact = try requiredRevisionDiffArtifact(
            executionArtifacts
        )
        let approval = try await persistApproval(
            verification: verification,
            commitExecutionArtifact: executionArtifacts.commitExecution,
            designDiffArtifact: revisionDiffArtifact,
            store: store
        )
        let promotion = try await promote(
            execution: execution,
            verification: verification,
            approval: approval,
            designDiffArtifact: revisionDiffArtifact,
            expectedGeneration: seeded.referenceGeneration,
            handle: database.handle,
            store: store
        )
        let mainRevision = try await database.handle.resolve(.named(.main))
        guard mainRevision == receipt.candidateRevision else {
            throw Sky130DFTDatabaseCandidateError.promotionDidNotAdvanceMain
        }
        let retentionReceipt = try await retain(
            receipt.candidateRevision,
            evidenceDigest: verification.value.bindingDigest,
            using: database.handle
        )
        let qualification = try await qualifyVerification(
            requirements: requirements,
            root: root,
            store: store
        )
        let release = try await release(
            execution: execution,
            executionArtifacts: executionArtifacts,
            dependencyArtifacts: dependencyArtifacts,
            importInput: importInput,
            planningArtifact: planning.artifact,
            planArtifact: planArtifact,
            verification: verification,
            approval: approval,
            promotion: promotion,
            qualification: qualification,
            retentionReceipt: retentionReceipt,
            store: store
        )
        let operationKey = registration.registration.key
        let finalRegistry = try await behaviorallyVerifiedRegistry(
            baseRegistry: registry,
            operationKey: operationKey,
            executionArtifacts: [
                executionArtifacts.commitExecution,
                revisionDiffArtifact,
                verification.artifact,
                promotion.execution.artifact,
                release.artifact,
            ],
            store: store
        )
        let lineage = try await DefaultXcircuiteAgentLoopLineageAssembler(
            workspaceStore: store,
            operationRegistry: finalRegistry
        ).assembleAndPersist(XcircuiteAgentLoopLineageAssemblyInput(
            lineageID: "sky130A-open-reference-dft-v1-lineage",
            resolvedEditContext: resolvedEditContext,
            dependencyArtifacts: dependencyArtifacts,
            dependencyContentArtifacts: [],
            dependencyVerificationArtifacts: [],
            planningProblem: planning.problem,
            planningProblemArtifact: planning.artifact,
            candidatePlan: plan,
            candidatePlanArtifact: planArtifact,
            candidateMutation: execution,
            candidateMutationArtifacts: executionArtifacts,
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
            reader: store
        ).audit(lineageArtifact: lineage.artifact)
        let bridgeRetained = executionArtifacts.importStageEvidence != nil
            && executionArtifacts.importStageResult != nil
        guard await database.session.shutdown() == .closed else {
            throw Sky130DFTDatabaseCandidateError.databaseShutdownFailed
        }
        _ = try await database.artifactAccessor.close().wait()
        return Sky130DFTAgentLoopAcceptanceResult(
            baseRevision: seeded.revision,
            candidateRevision: receipt.candidateRevision,
            protectedRevisionBeforePromotion: protectedRevisionBeforePromotion,
            mainRevision: mainRevision,
            targetFacetID: targetFacetID,
            importStageID: retainedStageResult.result.stageID,
            verifiedStageIDs: Set(verification.value.stageEvidence.map(\.stageID)),
            importEvidenceBridgeRetained: bridgeRetained,
            qualificationState: audited.qualificationState,
            lineageVerification: audited,
            operationRegistry: finalRegistry
        )
    }

    private func makeDatabase(
        root: URL
    ) async throws -> Sky130DFTSeedingDatabase {
        let registration = try XcircuiteDesignDatabaseRegistrationBuilder().build()
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(high: 801, low: 1)
        let locator = try DesignDatabaseLocator(
            namespace: "workspace",
            segments: ["acceptance", "sky130a-dft"]
        )
        let databaseID = try DesignDatabaseID(high: 801, low: 2)
        let genesisRevisionID = DesignRevisionID(high: 801, low: 3)
        let operationID = try DesignDatabaseOperationID(
            rawValue: "create-sky130A-dft-design"
        )
        let capabilities = try DesignCapabilitySet([])
        let genesis = try DesignDatabaseRuntimeGenesisRequest(
            locator: locator,
            databaseID: databaseID,
            genesisRevisionID: genesisRevisionID,
            authorizationSubjectScopeID: subjectScopeID,
            operationID: operationID,
            declaredFeatureCapabilities: capabilities,
            initialSchemaBundle: registration.designSchemaBundle,
            registrationDigest: registration.registrationDigest
        )
        let containerProvider = try XcircuiteManagedLocalSQLiteContainerProvider(
            rootDirectory: root.appending(
                path: "databases",
                directoryHint: .isDirectory
            )
        )
        let provider = DesignDatabaseRuntimeProvider(
            registration: registration,
            containerProvider: containerProvider,
            authorizationSubjectScopeID: subjectScopeID,
            creationRequestedAuthorization: DesignDatabaseAuthorizationGrantSet([
                .read,
                .proposeCandidate,
                .promoteReference,
                .retain,
                .inspectOwnOperationOutcome,
            ]),
            authorizer: Sky130DFTAuthorizer()
        )
        let handle = try await provider.create(
            DesignDatabaseCreateRequest(
                locator: locator,
                databaseID: databaseID,
                genesisRevisionID: genesisRevisionID,
                operationID: operationID,
                initialSchemaBundle: registration.designSchemaBundle,
                declaredFeatureCapabilities: capabilities,
                requestDigest: genesis.requestDigest
            )
        )
        return Sky130DFTSeedingDatabase(
            provider: provider,
            handle: handle,
            containerProvider: containerProvider,
            locator: locator,
            databaseID: databaseID,
            subjectScopeID: subjectScopeID
        )
    }

    private func openDatabaseWorkspace(
        seedingDatabase: Sky130DFTSeedingDatabase,
        expectedBaseRevision: DesignRevisionReference,
        importContext: FlowArtifactBinding,
        root: URL
    ) async throws -> Sky130DFTDatabaseWorkspace {
        guard await seedingDatabase.handle.close() == .closed,
              await seedingDatabase.provider.close() == .closed else {
            throw Sky130DFTDatabaseCandidateError.databaseShutdownFailed
        }
        guard case .local(_, let artifactRootID, _) = importContext.availability else {
            throw Sky130DFTDatabaseCandidateError.importContextNotLocal
        }
        let artifactAccessor = try ArtifactRootCapability(
            rootID: artifactRootID,
            directoryURL: root,
            digester: SHA256ContentDigester()
        )
        let profileID = try XcircuiteDatabaseProviderProfileID(
            rawValue: "managed-local-sqlite"
        )
        let authorizer = Sky130DFTAuthorizer()
        let requestedAuthorization = DesignDatabaseAuthorizationGrantSet([
            .read,
            .proposeCandidate,
            .promoteReference,
            .retain,
            .inspectOwnOperationOutcome,
        ])
        let runtime = try XcircuiteWorkspaceRuntime(
            providerRegistry: XcircuiteDatabaseProviderRegistry([
                XcircuiteDatabaseProviderBinding(
                    profileID: profileID,
                    containerProvider: seedingDatabase.containerProvider
                ),
            ]),
            authorizationSubjectScopeID: seedingDatabase.subjectScopeID,
            authorizer: authorizer,
            artifactAccessor: artifactAccessor
        )
        let mountID = try XcircuiteDatabaseMountID(rawValue: "dft-design")
        let mount = try XcircuiteDesignDatabaseMount(
            mountID: mountID,
            alias: XcircuiteDatabaseMountAlias(rawValue: "sky130A-dft"),
            providerProfileID: profileID,
            availabilityReference: XcircuiteDesignDatabaseAvailabilityReference(
                namespace: seedingDatabase.locator.namespace,
                segments: seedingDatabase.locator.segments
            ),
            expectedDatabaseID: seedingDatabase.databaseID,
            requestedAuthorization: requestedAuthorization,
            requiredFeatureCapabilities: [],
            necessity: .required,
            cachePolicy: .providerOnly
        )
        let manifest = XcircuiteProjectManifest(
            identity: FlowProjectIdentity(
                projectID: runID,
                displayName: "sky130A Open Reference DFT",
                topDesignName: "top"
            ),
            databaseMounts: [mount],
            files: [importContext]
        )
        let session = try await runtime.open(manifest: manifest)
        let handle = try await session.handle(for: mountID)
        let baseRevision = try await handle.resolve(.named(.main))
        let editContext = try await session.resolveEditContext(
            targetMountID: mountID,
            baseRevision: baseRevision,
            operationID: DesignDatabaseOperationID(
                rawValue: "sky130A-dft-candidate-commit"
            ),
            editBudget: XcircuiteDesignEditBudget(
                maximumPayloadByteCount: 4 * 1_024 * 1_024,
                maximumPrimitiveMutationCount: 4_096,
                maximumValidationWorkUnitCount: 65_536
            ),
            resolutionBudget: XcircuiteDependencyResolutionBudget(),
            resolvedAt: decidedAt.addingTimeInterval(-120)
        )
        guard baseRevision == expectedBaseRevision else {
            throw Sky130DFTDatabaseCandidateError.workspaceBaseRevisionMismatch
        }
        return Sky130DFTDatabaseWorkspace(
            session: session,
            handle: handle,
            editContext: editContext,
            artifactAccessor: artifactAccessor
        )
    }

    private func seedPrerequisiteFacets(
        using handle: any DesignDatabaseHandle
    ) async throws -> Sky130DFTSeededBase {
        let pdk = try makePDKState()
        var base = handle.genesisRevision
        var generation: UInt64 = 1

        let pdkPlan = try await plan(at: base, using: handle) { snapshot in
            try PDKDatabaseMutationPlanCompiler().compile(
                pdk,
                segmentID: DesignMutationPlanSegmentID(rawValue: "seed-pdk-process"),
                databaseID: handle.databaseID,
                baseRevision: base,
                designSchemaBundleDigest: snapshot.designSchemaBundleDigest,
                dependencyRootDigest: snapshot.dependencyRootDigest,
                semanticDependencyGraphDigest: snapshot.semanticDependencyGraphDigest,
                sourceEvidenceDigest: try dftDigest("seed-pdk")
            )
        }
        base = try await commitAndPromote(
            pdkPlan,
            operationName: "seed-dft-pdk",
            expectedGeneration: generation,
            using: handle
        )
        generation += 1

        let pdkRoot = try await facetRoot(
            PDKDatabaseFacet.process.designFacetID,
            at: base,
            using: handle
        )
        let pdkBinding = try PDKDatabaseFacetSourceBinding(
            sourceRevision: base,
            sourceRootDigest: pdkRoot
        )
        let library = try makeLibraryState(pdk: pdk, sourcePDK: pdkBinding)
        let libraryPlan = try await plan(at: base, using: handle) { snapshot in
            try StandardCellLibraryMutationPlanCompiler().compile(
                library,
                segmentID: DesignMutationPlanSegmentID(rawValue: "seed-standard-library"),
                databaseID: handle.databaseID,
                baseRevision: base,
                designSchemaBundleDigest: snapshot.designSchemaBundleDigest,
                dependencyRootDigest: snapshot.dependencyRootDigest,
                semanticDependencyGraphDigest: snapshot.semanticDependencyGraphDigest,
                sourceEvidenceDigest: try dftDigest("seed-library")
            )
        }
        base = try await commitAndPromote(
            libraryPlan,
            operationName: "seed-dft-library",
            expectedGeneration: generation,
            using: handle
        )
        generation += 1

        let rtl = RTLDesign(
            topModuleName: "top",
            modules: [RTLModule(id: "module-top", name: "top")]
        )
        let rtlPlan = try await plan(at: base, using: handle) { snapshot in
            try await LogicDatabaseMutationPlanCompiler().compile(
                .rtl(rtl),
                segmentID: DesignMutationPlanSegmentID(rawValue: "seed-dft-rtl"),
                baseSnapshot: snapshot,
                sourceEvidenceDigest: try dftDigest("seed-rtl")
            )
        }
        base = try await commitAndPromote(
            rtlPlan,
            operationName: "seed-dft-rtl",
            expectedGeneration: generation,
            using: handle
        )
        generation += 1

        let rtlRoot = try await facetRoot(
            LogicDatabaseFacet.rtl.designFacetID,
            at: base,
            using: handle
        )
        let sourceRTL = try LogicDatabaseFacetSourceBinding(
            sourceRevision: base,
            sourceFacet: .rtl,
            sourceRootDigest: rtlRoot
        )
        let gate = GateDesign(
            topModuleName: "top",
            modules: [GateModule(id: "gate-top", name: "top")]
        )
        let gatePlan = try await plan(at: base, using: handle) { snapshot in
            try await LogicDatabaseMutationPlanCompiler().compile(
                .gate(gate, sourceRTL: sourceRTL),
                segmentID: DesignMutationPlanSegmentID(rawValue: "seed-dft-gate"),
                baseSnapshot: snapshot,
                sourceEvidenceDigest: try dftDigest("seed-gate")
            )
        }
        base = try await commitAndPromote(
            gatePlan,
            operationName: "seed-dft-gate",
            expectedGeneration: generation,
            using: handle
        )
        generation += 1

        return Sky130DFTSeededBase(
            revision: base,
            referenceGeneration: generation,
            logicRoot: try await facetRoot(
                LogicDatabaseFacet.gate.designFacetID,
                at: base,
                using: handle
            ),
            libraryRoot: try await facetRoot(
                StandardCellLibraryDatabaseFacet.library.designFacetID,
                at: base,
                using: handle
            )
        )
    }

    private func makeImportInput(
        seeded: Sky130DFTSeededBase,
        store: XcircuiteWorkspaceStore
    ) async throws -> Sky130DFTImportInput {
        let sourceLogic = LogicDatabaseExactFacetBinding(
            sourceRevision: seeded.revision,
            sourceFacet: .gate,
            sourceRootDigest: seeded.logicRoot
        )
        let sourceLibrary = try StandardCellLibraryFacetSourceBinding(
            sourceRevision: seeded.revision,
            sourceRootDigest: seeded.libraryRoot
        )
        let source = try await persistRunArtifact(
            Data("sky130A-dft-source-constraints".utf8),
            logicalID: "dft-source",
            fileName: "source.json",
            role: .input,
            kind: .constraints,
            store: store
        )
        let resultValue = try makeDFTResult()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let result = try await persistRunArtifact(
            encoder.encode(resultValue),
            logicalID: "dft-result",
            fileName: "dft-result.json",
            role: .output,
            kind: .report,
            store: store
        )
        let contextValue = XcircuiteDFTStageImportContext(
            sourceLogic: sourceLogic,
            sourceLibrary: sourceLibrary,
            sourceArtifactLogicalID: source.logicalID,
            resultLogicalID: result.logicalID,
            metadata: ["corpus": runID]
        )
        let contextEncoder = JSONEncoder()
        contextEncoder.outputFormatting = [.sortedKeys]
        let context = try await store.persistProjectArtifact(
            content: contextEncoder.encode(contextValue),
            logicalID: "dft-import-context",
            relativePath: try ArtifactRelativePath(segments: [
                "inputs", "dft-import-context.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .request,
                format: .json
            ),
            mode: .immutable
        )
        return Sky130DFTImportInput(
            context: context,
            source: source,
            result: result
        )
    }

    private func retainImportStageResult(
        input: Sky130DFTImportInput,
        store: XcircuiteWorkspaceStore
    ) async throws -> XcircuiteVerifiedImportStageResult {
        let stageResult = FlowStageResult(
            stageID: "dft.scan-insertion",
            status: .succeeded,
            artifacts: [input.source, input.result]
        )
        _ = try await persistTestStageResult(
            stageResult,
            runID: sourceRunID,
            store: store
        )
        try await finalizeTestRun(
            runID: sourceRunID,
            stageResults: [stageResult],
            store: store
        )
        return try await XcircuiteRetainedImportStageResultResolver(
            workspaceStore: store
        ).resolve(
            runID: sourceRunID,
            stageID: stageResult.stageID,
            maximumReferencedArtifactByteCount: 16 * 1_024 * 1_024
        )
    }

    private func translateIntent(
        input: FlowArtifactBinding,
        registration: XcircuiteStageThenImportRegistration,
        registry: XcircuiteOperationRegistry,
        store: XcircuiteWorkspaceStore,
        root: URL
    ) async throws -> Sky130DFTPlanning {
        let sourceReference = XcircuitePlanningReference(
            refID: "dft-import-context",
            kind: registration.inputSchemaID,
            path: "inputs/dft-import-context.json",
            artifactID: input.reference.id.description
        )
        let intent = XcircuiteDesignIntentArtifact(
            intentID: "sky130A-open-reference-dft-v1-intent",
            sourceReferences: [sourceReference],
            initialStateReferences: [],
            objectives: [
                XcircuitePlanningObjective(
                    objectiveID: "import-completed-scan-design",
                    kind: "import-stage-result",
                    domain: "dft",
                    priority: "high",
                    sourceRefIDs: [sourceReference.refID],
                    target: "dft.design",
                    description: "Import the terminal scan-insertion result into one exact candidate revision."
                ),
            ],
            constraints: [],
            costModel: XcircuitePlanningCostModel(
                strategy: "deterministic-single-database",
                terms: []
            ),
            verificationGates: registration.requiredVerification.map {
                XcircuitePlanningVerificationGate(
                    gateID: $0.requirementID,
                    required: true,
                    description: "Retain exact \($0.requiredEvidenceType) evidence."
                )
            },
            resumeContract: XcircuitePlanningResumeContract(
                mode: "exact-stage-result",
                requiredArtifacts: registration.requiredVerification
                    .map(\.requiredEvidenceType)
                    .sorted(),
                blockedStates: ["missing-evidence", "stale-revision"]
            )
        )
        let data = try JSONEncoder().encode(intent)
        let intentArtifact = try await store.persistProjectArtifact(
            content: data,
            logicalID: "sky130A-dft-design-intent",
            relativePath: try ArtifactRelativePath(segments: [
                "inputs", "dft-design-intent.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .request,
                format: .json
            ),
            mode: .immutable
        )
        let draft = try await XcircuiteDesignIntentPlanningTranslator().translate(
            XcircuitePlanningTranslationContext(
                request: XcircuitePlanningProblemGenerationRequest(
                    runID: runID,
                    source: .initialDesignIntent
                ),
                summaryPath: "inputs/dft-design-intent.json",
                summaryData: data,
                layoutPath: nil,
                technologyPath: nil,
                repairHintPath: nil,
                repairHintData: nil,
                metricReportData: nil,
                actionDomainPath: nil,
                summaryArtifact: intentArtifact
            )
        )
        let problem = try await XcircuiteCandidateActionProposer(
            operationRegistry: registry
        ).attachExecutableActions(to: draft)
        let actions = problem.candidateActions.filter {
            $0.domainID == registration.registration.key.domainID
                && $0.operationID == registration.registration.key.operationID
        }
        guard actions.count == 1, let action = actions.first else {
            throw Sky130DFTDatabaseCandidateError.planningActionMissing
        }
        let artifact = try await XcircuitePlanningArtifactStore(
            workspaceStore: store,
            snapshotBuilder: XcircuiteActionDomainSnapshotBuilder(
                operationRegistry: registry
            )
        ).persistPlanningProblem(problem, runID: runID, projectRoot: root)
        return Sky130DFTPlanning(
            problem: problem,
            artifact: artifact,
            actionID: action.actionID
        )
    }

    private func verifyCandidate(
        execution: XcircuiteCandidateMutationExecution,
        executionArtifact: FlowArtifactBinding,
        inputs: [FlowArtifactBinding],
        requirements: [XcircuiteVerificationRequirement],
        registry: XcircuiteOperationRegistry,
        store: XcircuiteWorkspaceStore
    ) async throws -> Sky130DFTVerification {
        let flowRequirements = requirements.filter { $0.kind == .flowStage }
        let executors = try flowRequirements.map { requirement in
            guard let stageID = requirement.stageID,
                  let canonicalResultLogicalID = requirement
                    .canonicalResultLogicalID else {
                throw Sky130DFTDatabaseCandidateError.invalidRequirement
            }
            return Sky130AcceptanceFlowStageExecutor(
                stageID: stageID,
                canonicalResultLogicalID: canonicalResultLogicalID
            )
        }
        let runtime = try XcircuiteFlowRuntime(
            toolRegistry: ToolRegistry(),
            healthResults: [:],
            executors: executors,
            operationRegistry: registry,
            workspaceStore: store
        )
        var stageInputs: [XcircuiteCandidateVerificationStageInput] = []
        for requirement in flowRequirements {
            stageInputs.append(
                try await XcircuiteCandidateVerificationStageInputBuilder(
                    persistence: store
                ).build(
                    commitExecution: execution.commitExecution,
                    commitExecutionArtifact: executionArtifact,
                    requirement: requirement,
                    inputs: inputs.map { .artifact($0) },
                    maximumArtifactByteCount: 16 * 1_024 * 1_024
                )
            )
        }
        let flowRequest = FlowOperationRequest(
            workspaceID: try FlowWorkspaceID(rawValue: "sky130A-open-reference-dft-v1"),
            runID: runID,
            intent: "Verify the exact DFT candidate revision.",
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
        let dispatched = try await XcircuiteVerificationDispatcher(
            runner: runtime,
            artifactReader: store
        ).dispatch(XcircuiteVerificationDispatchRequest(
            commitExecution: execution.commitExecution,
            commitExecutionArtifact: executionArtifact,
            stageInputs: stageInputs,
            flowRequest: flowRequest
        ))
        let evidenceArtifact = try await XcircuiteVerificationEvidenceStore(
            workspaceStore: store
        ).persist(
            dispatched.evidenceBinding,
            commitExecutionArtifact: executionArtifact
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
            throw Sky130DFTDatabaseCandidateError
                .verificationArtifactSetIncomplete
        }
        return Sky130DFTVerification(
            value: dispatched.evidenceBinding,
            artifact: evidenceArtifact,
            retainedStageArtifacts: retained
        )
    }

    private func persistApproval(
        verification: Sky130DFTVerification,
        commitExecutionArtifact: FlowArtifactBinding,
        designDiffArtifact: FlowArtifactBinding,
        store: XcircuiteWorkspaceStore
    ) async throws -> Sky130DFTApproval {
        let value = FlowApprovalRecord(
            runID: runID,
            stageID: "candidate-promotion-review",
            verdict: .approved,
            reviewer: "sky130A-dft-human-reviewer",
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
        return Sky130DFTApproval(value: value, artifact: artifact)
    }

    private func promote(
        execution: XcircuiteCandidateMutationExecution,
        verification: Sky130DFTVerification,
        approval: Sky130DFTApproval,
        designDiffArtifact: FlowArtifactBinding,
        expectedGeneration: UInt64,
        handle: any DesignDatabaseHandle,
        store: XcircuiteWorkspaceStore
    ) async throws -> Sky130DFTPromotion {
        let request = FlowCandidatePromotionRequest(
            evidenceBinding: verification.value,
            evidenceBindingArtifact: verification.artifact,
            designDiffArtifact: designDiffArtifact,
            approvalArtifacts: [approval.artifact],
            targetReferenceName: "main",
            expectedGeneration: expectedGeneration,
            expectedRevision: execution.commitExecution.editScope.baseRevision
        )
        let authorizer = DefaultFlowCandidatePromotionAuthorizer(
            reader: store,
            policy: try FlowCandidatePromotionPolicy(
                policyID: "sky130A-dft-candidate-promotion",
                policyVersion: "1",
                requiredStageIDs: Set(
                    verification.value.stageEvidence.map(\.stageID)
                ),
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
        let promotionExecution = try await XcircuiteCandidatePromotionExecutor(
            handle: handle,
            ledger: store
        ).promote(
            authorization: authorization,
            decision: decision,
            request: request,
            operationID: DesignDatabaseOperationID(
                rawValue: "sky130A-dft-promote-main"
            ),
            currentTime: decidedAt
        )
        return Sky130DFTPromotion(
            decision: decision,
            authorization: authorization,
            policyArtifacts: policyArtifacts,
            execution: promotionExecution
        )
    }

    private func retain(
        _ revision: DesignRevisionReference,
        evidenceDigest: ContentDigest,
        using handle: any DesignDatabaseHandle
    ) async throws -> DesignRevisionRetentionReceipt {
        let operationID = try DesignDatabaseOperationID(
            rawValue: "sky130A-dft-release-retention"
        )
        let claimID = try DesignRevisionRetentionID(
            rawValue: "sky130A-open-reference-dft-v1-release"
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
        switch try await handle.retain(DesignRevisionRetentionRequest(
            operationID: operationID,
            claimID: claimID,
            revision: revision,
            reason: reason,
            evidenceDigest: evidenceDigest,
            requestDigest: requestDigest
        )) {
        case .applied(let receipt):
            return receipt
        case .rejected(let rejection):
            throw Sky130DFTDatabaseCandidateError.retentionRejected(
                String(describing: rejection.reason)
            )
        case .outcomeUnknown(let unknown):
            let status = try await handle.retentionStatus(
                operation: unknown.operation,
                requestDigest: unknown.requestDigest
            )
            guard case .applied(let receipt) = status else {
                throw Sky130DFTDatabaseCandidateError.retentionOutcomeUnresolved
            }
            return receipt
        }
    }

    private func qualifyVerification(
        requirements: [XcircuiteVerificationRequirement],
        root: URL,
        store: XcircuiteWorkspaceStore
    ) async throws -> Sky130DFTQualification {
        let toolID = "sky130-dft-agent-loop"
        let stageIDs = Set(
            requirements.compactMap { requirement in
                requirement.kind == .flowStage ? requirement.stageID : nil
            }
        ).union(["dft.scan-insertion"])
        let descriptor = ToolDescriptor(
            toolID: toolID,
            displayName: "sky130A DFT agent loop corpus",
            kind: .rtlVerification,
            version: "1",
            capabilities: stageIDs.sorted().map {
                ToolCapability(
                    operationID: $0,
                    inputFormats: [.json],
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
            Data("sky130-dft-agent-loop-v1\n".utf8),
            logicalID: "sky130-dft-agent-loop-identity",
            path: "qualification/agent-loop/dft/tool.identity",
            kind: .other,
            format: .raw,
            using: store
        )
        let processProfile = try await persistProjectArtifact(
            Data("sky130A-open-reference-dft-v1\n".utf8),
            logicalID: "sky130-dft-process-profile-identity",
            path: "qualification/agent-loop/dft/process-profile.identity",
            kind: .technology,
            format: .text,
            using: store
        )
        let qualificationProfile = try await persistProjectArtifact(
            Data("sky130A-dft-behavioral-profile\n".utf8),
            logicalID: "sky130-dft-profile-identity",
            path: "qualification/agent-loop/dft/profile.identity",
            kind: .ruleDeck,
            format: .text,
            using: store
        )
        let oracleIdentity = try await persistProjectArtifact(
            Data("sky130A-dft-corpus-oracle-v1\n".utf8),
            logicalID: "sky130-dft-corpus-oracle-identity",
            path: "qualification/agent-loop/dft/oracle.identity",
            kind: .other,
            format: .raw,
            using: store
        )
        let manifest = try await store.loadManifest()
        let artifacts = manifest.files.filter {
            $0.path.hasPrefix("qualification/test-fixtures/\(toolID)")
        }
        guard let record = artifacts.first(where: {
            $0.logicalID == "\(toolID)-qualification-record"
        }) else {
            throw Sky130DFTDatabaseCandidateError.qualificationRecordMissing
        }
        let scope = ToolQualificationScope(
            implementationID: descriptor.toolID,
            toolVersion: descriptor.version,
            binaryDigest: toolIdentity.reference.digest.hexadecimalValue,
            algorithmVersion: "sky130A-dft-corpus-v1",
            processProfileID: "sky130A-open-reference-dft-v1",
            processProfileDigest: processProfile.reference.digest.hexadecimalValue,
            deckDigest: qualificationProfile.reference.digest.hexadecimalValue,
            pdkID: "sky130A",
            pdkDigest: processProfile.reference.digest.hexadecimalValue,
            oracle: ToolOracleQualificationScope(
                implementationID: "sky130A-dft-corpus-oracle",
                version: "1",
                binaryDigest: oracleIdentity.reference.digest.hexadecimalValue
            )
        )
        guard scope.isCompleteForProduction else {
            throw Sky130DFTDatabaseCandidateError.qualificationScopeInvalid
        }
        return Sky130DFTQualification(
            recordArtifact: record,
            supportingArtifacts: artifacts.filter { $0 != record } + [
                toolIdentity,
                processProfile,
                qualificationProfile,
                oracleIdentity,
            ],
            scope: scope
        )
    }

    private func release(
        execution: XcircuiteCandidateMutationExecution,
        executionArtifacts: XcircuiteCandidateMutationExecutionArtifacts,
        dependencyArtifacts: XcircuiteWorkspaceDependencyArtifacts,
        importInput: Sky130DFTImportInput,
        planningArtifact: FlowArtifactBinding,
        planArtifact: FlowArtifactBinding,
        verification: Sky130DFTVerification,
        approval: Sky130DFTApproval,
        promotion: Sky130DFTPromotion,
        qualification: Sky130DFTQualification,
        retentionReceipt: DesignRevisionRetentionReceipt,
        store: XcircuiteWorkspaceStore
    ) async throws -> Sky130DFTRelease {
        guard case .committed(let commitReceipt) = execution
            .commitExecution.commitResult else {
            throw Sky130DFTDatabaseCandidateError.candidateNotCommitted
        }
        guard let pdkDigest = qualification.scope.pdkDigest else {
            throw Sky130DFTDatabaseCandidateError.qualificationScopeInvalid
        }
        let signoffBundle = SignoffBundle(
            bundleID: "sky130A-open-reference-dft-v1-signoff",
            profileID: "sky130A-dft-behavioral",
            designDigest: commitReceipt.stateDigest.hexadecimalValue,
            pdkDigest: pdkDigest,
            finalLayoutDigest: commitReceipt.stateDigest.hexadecimalValue,
            axisResults: ReleaseSignoffAxis.allCases.map { axis in
                if axis == .rtlLint {
                    return SignoffAxisResult(
                        axis: axis,
                        disposition: .passed,
                        evidenceIDs: ["rtl-lint-evidence"],
                        reason: "The retained RTL lint stage passed for the exact DFT candidate revision."
                    )
                }
                return SignoffAxisResult(
                    axis: axis,
                    disposition: .profileApprovedNotApplicable,
                    reason: "The behavioral DFT corpus does not claim this production signoff axis."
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
            throw Sky130DFTDatabaseCandidateError.signoffBundleNotReady
        }
        let signoffArtifact = try await Sky130AcceptanceApprovalSupport.persistSignoffBundle(
            signoffBundle.canonicalData(),
            logicalID: "sky130A-dft-signoff-bundle",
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
                logicalID: signoffArtifact.logicalID,
                reference: signoffArtifact.reference,
                availability: signoffArtifact.availability
            ),
            designDigest: signoffBundle.designDigest,
            pdkDigest: signoffBundle.pdkDigest,
            finalLayoutDigest: signoffBundle.finalLayoutDigest
        )
        let designDiffArtifact = try requiredRevisionDiffArtifact(
            executionArtifacts
        )
        let reviewedStageData = try JSONEncoder().encode(FlowStageResult(
            stageID: "release-signoff-review",
            status: .succeeded,
            artifacts: [signoffArtifact]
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
            producer: signoffArtifact.producer,
            action: FlowRunActionRecord(
                actionID: "release-reviewed-stage-" + reviewedReference.digest.hexadecimalValue,
                runID: runID, stageID: "release-signoff-review",
                actor: .init(kind: .system, identifier: "release-signoff"),
                actionKind: "release.retainReviewedStageResult", status: .succeeded,
                inputs: [signoffArtifact.reference], outputs: [reviewedReference],
                createdAt: decidedAt.addingTimeInterval(45)
            )
        )
        let reviewedStageArtifact = try #require(reviewedLedger.artifacts.first {
            $0.logicalID == reviewedLogicalID && $0.reference == reviewedReference
        })
        let releaseApproval = FlowApprovalRecord(
            runID: runID,
            stageID: "release-signoff-review",
            verdict: .approved,
            reviewer: "sky130A-dft-release-reviewer",
            reviewerKind: .human,
            createdAt: decidedAt.addingTimeInterval(60),
            evidence: FlowApprovalEvidenceBinding(
                plan: executionArtifacts.commitExecution,
                stageResult: reviewedStageArtifact,
                designDiff: designDiffArtifact
            )
        )
        let releaseApprovalArtifact = try await Sky130AcceptanceApprovalSupport.persist(
            releaseApproval,
            commitExecutionArtifact: executionArtifacts.commitExecution,
            reviewedStageArtifact: reviewedStageArtifact,
            designDiffArtifact: designDiffArtifact,
            using: store
        )
        var additionalArtifacts = [
            dependencyArtifacts.graph,
            dependencyArtifacts.resolutionEvidence,
            importInput.context,
            importInput.source,
            importInput.result,
            planningArtifact,
            planArtifact,
            executionArtifacts.mutationPlan,
            executionArtifacts.commitExecution,
            designDiffArtifact,
            verification.artifact,
            promotion.policyArtifacts.decision,
            promotion.policyArtifacts.authorization,
            promotion.execution.artifact,
            approval.artifact,
        ]
        additionalArtifacts.append(contentsOf: verification.retainedStageArtifacts)
        additionalArtifacts.append(contentsOf: qualification.supportingArtifacts)
        if let importStageEvidence = executionArtifacts.importStageEvidence {
            additionalArtifacts.append(importStageEvidence)
        }
        if let importStageResult = executionArtifacts.importStageResult {
            additionalArtifacts.append(importStageResult)
        }
        additionalArtifacts.append(contentsOf: executionArtifacts.importStageArtifacts)
        let bundle = try DefaultReleaseExactBundleBuilder().build(
            ReleaseExactBundleBuildRequest(
                rootRevision: commitReceipt.candidateRevision,
                reviewedStageResultData: reviewedStageData,
                databaseRevisions: [ReleaseDatabaseRevisionBinding(
                    databaseRole: "design",
                    revision: commitReceipt.candidateRevision
                )],
                semanticDependencyGraphDigest: execution.commitExecution
                    .editScope.semanticGraphDigest,
                signoffBundle: signoffBundle,
                signoffBundleReference: signoffReference,
                approval: releaseApproval,
                approvalArtifacts: [releaseApprovalArtifact],
                toolQualificationRequests: [],
                qualificationRecordArtifacts: [qualification.recordArtifact],
                additionalContentIdentities: Set(additionalArtifacts)
                    .map(\.reference.id),
                retentionReceipts: [retentionReceipt]
            )
        )
        let artifact = try await XcircuiteReleaseExactBundleStore(
            workspaceStore: store
        ).persist(bundle, runID: runID)
        return Sky130DFTRelease(
            value: bundle,
            artifact: artifact,
            approvalArtifact: releaseApprovalArtifact
        )
    }

    private func behaviorallyVerifiedRegistry(
        baseRegistry: XcircuiteOperationRegistry,
        operationKey: XcircuiteOperationKey,
        executionArtifacts: [FlowArtifactBinding],
        store: XcircuiteWorkspaceStore
    ) async throws -> XcircuiteOperationRegistry {
        guard let registration = baseRegistry.registration(for: operationKey) else {
            throw Sky130DFTDatabaseCandidateError.importRegistrationMissing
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

    private func requiredRevisionDiffArtifact(
        _ artifacts: XcircuiteCandidateMutationExecutionArtifacts
    ) throws -> FlowArtifactBinding {
        guard let revisionDiff = artifacts.revisionDiff else {
            throw Sky130DFTDatabaseCandidateError.candidateRevisionDiffMissing
        }
        return revisionDiff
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

    private func verificationRequirements() throws -> [
        XcircuiteVerificationRequirement
    ] {
        let stageIDs: Set<String> = [
            "rtl.lint",
            "logic.synthesize",
            "logic.equivalence",
            "dft.oracle-correlation",
            "physical.review",
            "timing.sta",
        ]
        let contracts = try [
            XcircuiteCanonicalMutationVerificationContract.contracts(
                forFacetID: "logic.rtl"
            ),
            XcircuiteCanonicalMutationVerificationContract.contracts(
                forFacetID: "logic.gate"
            ),
            XcircuiteCanonicalMutationVerificationContract.contracts(
                forFacetID: "dft.design"
            ),
            XcircuiteCanonicalMutationVerificationContract.contracts(
                forFacetID: "physical.implementation"
            ),
            XcircuiteCanonicalMutationVerificationContract.contracts(
                forFacetID: "timing.design"
            ),
        ].flatMap { $0 }
        var contractsByStageID: [
            String: XcircuiteCanonicalMutationVerificationContract
        ] = [:]
        for contract in contracts where stageIDs.contains(contract.stageID) {
            if let existing = contractsByStageID[contract.stageID],
               existing != contract {
                throw Sky130DFTDatabaseCandidateError
                    .conflictingVerificationStageContract(contract.stageID)
            }
            contractsByStageID[contract.stageID] = contract
        }
        let flowRequirements = contractsByStageID.values.map { contract in
                XcircuiteVerificationRequirement(
                    requirementID: "dft-corpus-\(contract.stageID)-verification",
                    kind: .flowStage,
                    stageID: contract.stageID,
                    requiredEvidenceType: contract.evidenceType,
                    canonicalResultLogicalID: contract.canonicalResultLogicalID,
                    attestationLogicalID: contract.attestationLogicalID
                )
            }
            .sorted { ($0.stageID ?? "") < ($1.stageID ?? "") }
        guard Set(flowRequirements.compactMap(\.stageID)) == stageIDs else {
            throw Sky130DFTDatabaseCandidateError.invalidRequirement
        }
        return flowRequirements + [
            XcircuiteVerificationRequirement(
                requirementID: "dft-corpus-human-review",
                kind: .review,
                requiredEvidenceType: "human-review"
            ),
            XcircuiteVerificationRequirement(
                requirementID: "dft-corpus-human-approval",
                kind: .approval,
                requiredEvidenceType: "human-approval"
            ),
        ]
    }

    private func stageImportRegistration(
        requirements: [XcircuiteVerificationRequirement],
        inputReader: any XcircuiteMutationInputReading
    ) throws -> XcircuiteStageThenImportRegistration {
        let spec = XcircuiteFlowStageExecutorSpec.dftExecution(.init(
            stageID: "dft.scan-insertion",
            operation: .scanInsertion,
            requestPath: "inputs/dft-scan-request.json"
        ))
        let registrations = try XcircuiteStageImportRegistrations.make(
            executors: [spec],
            inputReader: inputReader
        )
        guard registrations.count == 1, let base = registrations.first else {
            throw Sky130DFTDatabaseCandidateError.importRegistrationMissing
        }
        return XcircuiteStageThenImportRegistration(
            domainID: base.registration.key.domainID,
            handlerVersion: "\(base.registration.handlerVersion)+dft-corpus-v1",
            handlerIdentity: "Xcircuite.DFTAcceptance+\(base.registration.handlerIdentity)",
            spec: base.spec,
            inputSchemaID: base.inputSchemaID,
            targetFacetIDs: base.targetFacetIDs,
            requiredVerification: requirements,
            importPlanner: base.importPlanner,
            proposer: XcircuiteCanonicalMutationActionProposer(
                operationKey: base.registration.key,
                inputSchemaID: base.inputSchemaID,
                verificationGateIDs: requirements.map(\.requirementID)
            )
        )
    }

    private func requireDFTFacet(
        _ facetID: DesignFacetID,
        revision: DesignRevisionReference,
        using handle: any DesignDatabaseHandle
    ) async throws {
        let snapshot = try await handle.openSnapshot(at: revision)
        let exists = snapshot.facetRoots.contains { $0.facetID == facetID }
        guard await snapshot.close() == .closed else {
            throw Sky130DFTDatabaseCandidateError.snapshotShutdownFailed
        }
        guard exists else {
            throw Sky130DFTDatabaseCandidateError.dftFacetMissing
        }
    }

    private func plan(
        at revision: DesignRevisionReference,
        using handle: any DesignDatabaseHandle,
        compile: (DesignReadSnapshotView) async throws -> DesignMutationPlan
    ) async throws -> DesignMutationPlan {
        let snapshot = try await handle.openSnapshot(at: revision)
        do {
            let result = try await compile(DesignReadSnapshotView(snapshot))
            guard await snapshot.close() == .closed else {
                throw Sky130DFTDatabaseCandidateError.snapshotShutdownFailed
            }
            return result
        } catch {
            _ = await snapshot.close()
            throw error
        }
    }

    private func commitAndPromote(
        _ plan: DesignMutationPlan,
        operationName: String,
        expectedGeneration: UInt64,
        using handle: any DesignDatabaseHandle
    ) async throws -> DesignRevisionReference {
        let operationID = try DesignDatabaseOperationID(rawValue: operationName)
        let requestDigest = try DesignMutationPlanDigest.request(
            operationID: operationID,
            planDigest: plan.planDigest,
            using: SHA256ContentDigester()
        )
        let candidate: DesignRevisionReference
        switch try await handle.submit(DesignCommitSubmission(
            operationID: operationID,
            plan: plan,
            requestDigest: requestDigest
        )) {
        case .committed(let receipt):
            candidate = receipt.candidateRevision
        case .rejected(let rejection):
            throw Sky130DFTDatabaseCandidateError.seedCommitFailed(
                String(describing: rejection)
            )
        case .outcomeUnknown:
            throw Sky130DFTDatabaseCandidateError.seedCommitFailed(
                "outcome unknown"
            )
        }
        let promotionID = try DesignDatabaseOperationID(
            rawValue: "promote-\(operationName)"
        )
        let promotionDigest = try DesignReferenceUpdateDigest.request(
            operationID: promotionID,
            name: .main,
            expectedGeneration: expectedGeneration,
            expectedRevision: plan.baseRevision,
            desiredRevision: candidate,
            using: SHA256ContentDigester()
        )
        switch try await handle.compareAndSetReference(
            DesignReferenceUpdateRequest(
                operationID: promotionID,
                name: .main,
                expectedGeneration: expectedGeneration,
                expectedRevision: plan.baseRevision,
                desiredRevision: candidate,
                requestDigest: promotionDigest
            )
        ) {
        case .applied(let receipt):
            guard receipt.currentRevision == candidate else {
                throw Sky130DFTDatabaseCandidateError.seedPromotionFailed
            }
        case .rejected, .outcomeUnknown:
            throw Sky130DFTDatabaseCandidateError.seedPromotionFailed
        }
        return candidate
    }

    private func facetRoot(
        _ facetID: DesignFacetID,
        at revision: DesignRevisionReference,
        using handle: any DesignDatabaseHandle
    ) async throws -> ContentDigest {
        let snapshot = try await handle.openSnapshot(at: revision)
        let root = snapshot.facetRoots.first { $0.facetID == facetID }?.digest
        guard await snapshot.close() == .closed else {
            throw Sky130DFTDatabaseCandidateError.snapshotShutdownFailed
        }
        guard let root else {
            throw Sky130DFTDatabaseCandidateError.prerequisiteFacetMissing(
                facetID.rawValue
            )
        }
        return root
    }

    private func persistRunArtifact(
        _ content: Data,
        logicalID: String,
        fileName: String,
        role: ArtifactRole,
        kind: ArtifactKind,
        store: XcircuiteWorkspaceStore
    ) async throws -> FlowArtifactBinding {
        try await store.persistArtifact(
            content: content,
            logicalID: logicalID,
            relativePath: ArtifactRelativePath(segments: [
                ".xcircuite", "runs", sourceRunID, "stages",
                "dft.scan-insertion", "raw", fileName,
            ]),
            descriptor: ArtifactDescriptor(
                role: role,
                kind: kind,
                format: .json
            ),
            runID: sourceRunID,
            producer: ProducerIdentity(
                kind: .engine,
                identifier: "dft.scan-insertion",
                version: "1"
            ),
            mode: .immutable
        )
    }

    private func makeDFTResult() throws -> DFTResult {
        let architecture = DFTScanArchitecture(
            name: "top-scan",
            clocks: [
                DFTScanClock(
                    id: "scan-clock",
                    signalName: "scan_clk",
                    periodNanoseconds: 10
                ),
            ],
            domains: [
                DFTScanDomain(
                    id: "scan-domain",
                    clockID: "scan-clock",
                    chainCount: 1,
                    estimatedElementCount: 4
                ),
            ],
            scanEnableSignal: "scan_enable",
            testModeSignal: "test_mode"
        )
        return try DFTResult(
            schemaVersion: 1,
            runID: sourceRunID,
            status: .completed,
            provenance: DFTExecutionSupport.provenance(
                engineID: "dft.scan-insertion",
                implementationID: "sky130A-deterministic-scan-fixture",
                implementationVersion: "1",
                startedAt: Date(timeIntervalSince1970: 0),
                completedAt: Date(timeIntervalSince1970: 1),
                seed: 1
            ),
            payload: DFTPayload(
                transformedDesign: nil,
                faultCoverage: nil,
                scanPlan: DFTScanPlan(
                    architecture: architecture,
                    chains: [
                        DFTScanChain(
                            id: "scan-chain",
                            domainID: "scan-domain",
                            index: 0,
                            estimatedElementCount: 4,
                            scanInSignal: "scan_in",
                            scanOutSignal: "scan_out"
                        ),
                    ],
                    totalEstimatedElementCount: 4,
                    maximumEstimatedChainLength: 4
                )
            )
        )
    }

    private func makeLayoutState(
        pdk: PDKDatabaseProcessState,
        revision: DesignRevisionReference,
        pdkRoot: ContentDigest
    ) throws -> LayoutDatabaseState {
        guard let childID = UUID(
            uuidString: "00000000-0000-0000-0000-000000000101"
        ), let topID = UUID(
            uuidString: "00000000-0000-0000-0000-000000000102"
        ), let netID = UUID(
            uuidString: "00000000-0000-0000-0000-000000000103"
        ), let shapeID = UUID(
            uuidString: "00000000-0000-0000-0000-000000000104"
        ), let instanceID = UUID(
            uuidString: "00000000-0000-0000-0000-000000000105"
        ) else {
            throw Sky130DFTDatabaseCandidateError.invalidFixtureIdentity
        }
        let child = LayoutCell(id: childID, name: "scan-cell")
        let top = LayoutCell(
            id: topID,
            name: "top",
            shapes: [
                LayoutShape(
                    id: shapeID,
                    layer: LayoutLayerID(name: "M1", purpose: "drawing"),
                    netID: netID,
                    geometry: .rect(LayoutRect(
                        origin: .zero,
                        size: LayoutSize(width: 10, height: 10)
                    ))
                ),
            ],
            instances: [
                LayoutInstance(
                    id: instanceID,
                    cellID: childID,
                    name: "U_SCAN"
                ),
            ],
            nets: [LayoutNet(id: netID, name: "vdd")]
        )
        return try LayoutDatabaseState(
            pdk: pdk,
            sourcePDK: PDKDatabaseFacetSourceBinding(
                sourceRevision: revision,
                sourceRootDigest: pdkRoot
            ),
            sourceArtifact: reference(
                "canonical-layout",
                kind: .layout,
                format: .oasis
            ),
            document: LayoutDocument(
                name: "sky130-canonical-lineage",
                cells: [child, top],
                topCellID: topID
            )
        )
    }

    private func makePhysicalState(
        revision: DesignRevisionReference,
        handle: any DesignDatabaseHandle
    ) async throws -> PhysicalDatabaseState {
        try PhysicalDatabaseState(
            sourceLogic: LogicDatabaseExactFacetBinding(
                sourceRevision: revision,
                sourceFacet: .gate,
                sourceRootDigest: try await facetRoot(
                    LogicDatabaseFacet.gate.designFacetID,
                    at: revision,
                    using: handle
                )
            ),
            sourcePDK: PDKDatabaseFacetSourceBinding(
                sourceRevision: revision,
                sourceRootDigest: try await facetRoot(
                    PDKDatabaseFacet.process.designFacetID,
                    at: revision,
                    using: handle
                )
            ),
            sourceLibrary: StandardCellLibraryFacetSourceBinding(
                sourceRevision: revision,
                sourceRootDigest: try await facetRoot(
                    StandardCellLibraryDatabaseFacet.library.designFacetID,
                    at: revision,
                    using: handle
                )
            ),
            sourceArtifact: reference(
                "canonical-physical",
                kind: .layout,
                format: .def
            ),
            snapshot: PhysicalDesignSnapshot(
                topCell: "top",
                die: PhysicalDesignSnapshot.Rect(
                    x: 0,
                    y: 0,
                    width: 100_000,
                    height: 100_000
                ),
                core: PhysicalDesignSnapshot.Rect(
                    x: 10_000,
                    y: 10_000,
                    width: 80_000,
                    height: 80_000
                ),
                cells: [
                    PhysicalDesignSnapshot.Cell(
                        id: "U_SCAN",
                        master: "scan-cell",
                        x: 20_000,
                        y: 20_000,
                        width: 1_000,
                        height: 1_000,
                        placed: true
                    ),
                ]
            )
        )
    }

    private func makeParasiticState(
        revision: DesignRevisionReference,
        handle: any DesignDatabaseHandle
    ) async throws -> ParasiticDatabaseState {
        let net = ParasiticNet(
            name: NetName("vdd"),
            nodes: [
                ParasiticNode(
                    name: NodeName("vdd-pin"),
                    kind: .pin,
                    instancePath: nil,
                    coordinate: nil
                ),
                ParasiticNode(
                    name: NodeName("vdd-route"),
                    kind: .internal,
                    instancePath: nil,
                    coordinate: nil
                ),
            ],
            totalGroundCapF: 0,
            totalCouplingCapF: 0,
            totalResistanceOhm: 1
        )
        return try ParasiticDatabaseState(
            sourceLayout: LayoutDatabaseFacetSourceBinding(
                sourceRevision: revision,
                sourceRootDigest: try await facetRoot(
                    LayoutDatabaseFacet.layout.designFacetID,
                    at: revision,
                    using: handle
                )
            ),
            sourcePDK: PDKDatabaseFacetSourceBinding(
                sourceRevision: revision,
                sourceRootDigest: try await facetRoot(
                    PDKDatabaseFacet.process.designFacetID,
                    at: revision,
                    using: handle
                )
            ),
            sourceArtifact: reference(
                "canonical-parasitics",
                kind: .parasitics,
                format: .spef
            ),
            parasitics: ParasiticIR(
                version: ParasiticIR.currentVersion,
                cornerID: PEXCornerID("tt"),
                units: .canonical,
                nets: [net],
                elements: [
                    ParasiticElement(
                        id: "vdd-r1",
                        kind: .resistor,
                        nodeA: NodeRef(
                            netName: NetName("vdd"),
                            nodeName: NodeName("vdd-pin")
                        ),
                        nodeB: NodeRef(
                            netName: NetName("vdd"),
                            nodeName: NodeName("vdd-route")
                        ),
                        value: 1,
                        source: .extracted
                    ),
                ],
                metadata: [:]
            )
        )
    }

    private func makeTimingState(
        revision: DesignRevisionReference,
        handle: any DesignDatabaseHandle
    ) async throws -> TimingDatabaseState {
        try TimingDatabaseState(
            sourceLogic: LogicDatabaseExactFacetBinding(
                sourceRevision: revision,
                sourceFacet: .gate,
                sourceRootDigest: try await facetRoot(
                    LogicDatabaseFacet.gate.designFacetID,
                    at: revision,
                    using: handle
                )
            ),
            sourceLibrary: StandardCellLibraryFacetSourceBinding(
                sourceRevision: revision,
                sourceRootDigest: try await facetRoot(
                    StandardCellLibraryDatabaseFacet.library.designFacetID,
                    at: revision,
                    using: handle
                )
            ),
            designArtifact: reference(
                "canonical-timing-design",
                kind: .netlist,
                format: .verilog
            ),
            constraintArtifact: reference(
                "canonical-timing-constraints",
                kind: .constraints,
                format: .sdc
            ),
            design: TimingDesign(
                topDesignName: "top",
                ports: [
                    TimingDesign.Port(
                        name: "clk",
                        direction: .input,
                        clock: "clk"
                    ),
                    TimingDesign.Port(name: "out", direction: .output),
                ],
                instances: [],
                nets: [
                    TimingDesign.Net(name: "clk"),
                    TimingDesign.Net(name: "out"),
                ]
            ),
            constraints: TimingConstraintSet(clocks: [
                TimingConstraintSet.Clock(
                    name: "clk",
                    source: "clk",
                    period: 1e-9
                ),
            ]),
            libraries: [TimingLibrary(name: "sky130A")]
        )
    }

    private func makeBoundDFTState(
        revision: DesignRevisionReference,
        handle: any DesignDatabaseHandle
    ) async throws -> DFTDatabaseState {
        guard let scanPlan = try makeDFTResult().payload.scanPlan else {
            throw Sky130DFTDatabaseCandidateError.dftScanPlanMissing
        }
        return try DFTDatabaseState(
            sourceLogic: LogicDatabaseExactFacetBinding(
                sourceRevision: revision,
                sourceFacet: .gate,
                sourceRootDigest: try await facetRoot(
                    LogicDatabaseFacet.gate.designFacetID,
                    at: revision,
                    using: handle
                )
            ),
            sourceLibrary: StandardCellLibraryFacetSourceBinding(
                sourceRevision: revision,
                sourceRootDigest: try await facetRoot(
                    StandardCellLibraryDatabaseFacet.library.designFacetID,
                    at: revision,
                    using: handle
                )
            ),
            sourceTiming: TimingDatabaseFacetSourceBinding(
                sourceRevision: revision,
                sourceRootDigest: try await facetRoot(
                    TimingDatabaseFacet.timing.designFacetID,
                    at: revision,
                    using: handle
                )
            ),
            sourceArtifact: reference(
                "canonical-dft",
                kind: .constraints,
                format: .json
            ),
            scanPlan: scanPlan
        )
    }

    private func makePDKState() throws -> PDKDatabaseProcessState {
        let formats: [(String, PDKAssetRole, ArtifactKind, ArtifactFormat)] = [
            ("lef", .lef, .technology, .lef),
            ("gds", .gdsii, .layout, .gdsii),
            ("spice", .spice, .model, .spice),
            ("liberty", .liberty, .model, .liberty),
        ]
        let manifest = PDKManifest(
            processID: "sky130A",
            version: "open-reference-v1",
            assets: formats.map { id, role, kind, format in
                PDKAssetReference(
                    assetID: id,
                    role: role,
                    path: "\(id).\(format.rawValue)",
                    kind: kind,
                    format: format,
                    cornerIDs: id == "spice" || id == "liberty" ? ["tt"] : []
                )
            },
            layers: [
                PDKLayerDefinition(
                    layerID: "metal1",
                    name: "M1",
                    number: 10,
                    purpose: .metal,
                    isRoutingLayer: true
                ),
            ],
            devices: [
                PDKDeviceDefinition(
                    deviceID: "scan-cell",
                    modelName: "scan_cell_model",
                    terminals: [
                        PDKDeviceTerminal(name: "Q", role: .output, order: 0),
                    ]
                ),
            ],
            corners: [
                PDKCornerDefinition(
                    cornerID: "tt",
                    pvt: PDKPVTCondition(
                        process: PDKProcessCorner(name: "tt", nominal: true),
                        voltage: 1.8,
                        temperatureCelsius: 25
                    ),
                    assetIDs: ["spice", "liberty"]
                ),
            ],
            crossViewMappings: [
                PDKCrossViewMapping(
                    mappingID: "lef-map",
                    view: .lef,
                    assetID: "lef",
                    deviceIDs: ["scan-cell"]
                ),
                PDKCrossViewMapping(
                    mappingID: "gds-map",
                    view: .gdsii,
                    assetID: "gds",
                    layerIDs: ["metal1"]
                ),
                PDKCrossViewMapping(
                    mappingID: "spice-map",
                    view: .spice,
                    assetID: "spice",
                    deviceIDs: ["scan-cell"],
                    cornerIDs: ["tt"]
                ),
                PDKCrossViewMapping(
                    mappingID: "liberty-map",
                    view: .liberty,
                    assetID: "liberty",
                    deviceIDs: ["scan-cell"],
                    cornerIDs: ["tt"]
                ),
            ]
        )
        let assets = try Dictionary(
            uniqueKeysWithValues: formats.map { id, _, kind, format in
                (
                    id,
                    try reference(
                        id,
                        kind: ArtifactKind(rawValue: "pdk.\(kind.rawValue)"),
                        format: format
                    )
                )
            }
        )
        return try PDKDatabaseProcessState(
            manifest: manifest,
            manifestArtifact: reference(
                "manifest",
                kind: ArtifactKind(rawValue: "pdk.technology"),
                format: .json
            ),
            assetArtifacts: assets
        )
    }

    private func makeLibraryState(
        pdk: PDKDatabaseProcessState,
        sourcePDK: PDKDatabaseFacetSourceBinding
    ) throws -> StandardCellLibraryState {
        let formats: [(String, PDKStandardViewFormat, ArtifactKind)] = [
            ("lef", .lef, .technology),
            ("gds", .gdsii, .layout),
            ("spice", .spice, .model),
            ("liberty", .liberty, .model),
        ]
        let views = try formats.map { id, format, kind in
            guard let sourceArtifact = pdk.assets.first(where: {
                $0.assetID == id
            })?.content else {
                throw Sky130DFTDatabaseCandidateError.pdkAssetMissing(id)
            }
            let source = try ArtifactLocator(
                location: ArtifactLocation(
                    workspaceRelativePath: "views/\(id).\(format.rawValue)"
                ),
                role: .input,
                kind: kind,
                format: format.fileFormat
            )
            let inspection = PDKStandardViewIR(
                format: format,
                source: source,
                sourceArtifact: sourceArtifact,
                libraryName: "SKY130A",
                layerNames: format == .lef ? ["M1"] : [],
                physicalLayerNumbers: format == .gdsii ? [10] : [],
                cellNames: format == .lef || format == .liberty
                    ? ["scan-cell"] : [],
                modelNames: format == .spice ? ["scan_cell_model"] : [],
                cornerNames: format == .spice || format == .liberty
                    ? ["tt"] : [],
                libertyCells: format == .liberty
                    ? [PDKLibertyCell(name: "scan-cell", pinNames: ["Q"], area: 1)]
                    : [],
                elementCount: 1
            )
            return try StandardCellLibraryView(
                assetID: id,
                inspection: inspection
            )
        }
        return try StandardCellLibraryState(
            libraryID: "sky130A-standard-cells",
            pdk: pdk,
            sourcePDK: sourcePDK,
            views: views
        )
    }

    private func reference(
        _ identity: String,
        kind: ArtifactKind,
        format: ArtifactFormat
    ) throws -> ArtifactReference {
        ArtifactReference(
            id: try ArtifactID(
                digest: dftDigest("artifact-\(identity)"),
                byteCount: 100
            ),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: kind,
                format: format
            )
        )
    }

    private func dftDigest(_ value: String) throws -> ContentDigest {
        try SHA256ContentDigester().digest(data: Data(value.utf8))
    }

    private func remove(_ root: URL) throws {
        guard FileManager.default.fileExists(atPath: root.path()) else {
            return
        }
        try FileManager.default.removeItem(at: root)
    }
}

private struct Sky130DFTSeedingDatabase {
    let provider: DesignDatabaseRuntimeProvider
    let handle: any DesignDatabaseHandle
    let containerProvider: XcircuiteManagedLocalSQLiteContainerProvider
    let locator: DesignDatabaseLocator
    let databaseID: DesignDatabaseID
    let subjectScopeID: DesignAuthorizationSubjectScopeID
}

private struct Sky130DFTDatabaseWorkspace {
    let session: XcircuiteWorkspaceSession
    let handle: any DesignDatabaseHandle
    let editContext: XcircuiteResolvedDesignEditContext
    let artifactAccessor: ArtifactRootCapability
}

private struct Sky130DFTSeededBase {
    let revision: DesignRevisionReference
    let referenceGeneration: UInt64
    let logicRoot: ContentDigest
    let libraryRoot: ContentDigest
}

private struct Sky130DFTImportInput {
    let context: FlowArtifactBinding
    let source: FlowArtifactBinding
    let result: FlowArtifactBinding
}

private struct Sky130DFTPlanning {
    let problem: XcircuiteCircuitPlanningProblem
    let artifact: FlowArtifactBinding
    let actionID: String
}

private struct Sky130DFTVerification {
    let value: FlowCandidateEvidenceBinding
    let artifact: FlowArtifactBinding
    let retainedStageArtifacts: [FlowArtifactBinding]
}

private struct Sky130DFTApproval {
    let value: FlowApprovalRecord
    let artifact: FlowArtifactBinding
}

private struct Sky130DFTPromotion {
    let decision: FlowCandidatePromotionDecision
    let authorization: FlowCandidatePromotionAuthorization
    let policyArtifacts: XcircuiteCandidatePromotionPolicyArtifacts
    let execution: XcircuiteCandidatePromotionExecution
}

private struct Sky130DFTQualification {
    let recordArtifact: FlowArtifactBinding
    let supportingArtifacts: [FlowArtifactBinding]
    let scope: ToolQualificationScope
}

private struct Sky130DFTRelease {
    let value: ReleaseExactBundle
    let artifact: FlowArtifactBinding
    let approvalArtifact: FlowArtifactBinding
}

private struct Sky130DFTAuthorizer: DesignDatabaseAuthorizing {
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
                "The sky130 DFT public authorizer inherited the internal Runtime storage role."
            )
        }
    }
}

private enum Sky130DFTDatabaseCandidateError: Error {
    case cleanupFailed(primary: String, cleanup: String)
    case invalidFixtureIdentity
    case canonicalDomainReadbackMismatch
    case dftScanPlanMissing
    case databaseShutdownFailed
    case importContextNotLocal
    case workspaceBaseRevisionMismatch
    case snapshotShutdownFailed
    case seedCommitFailed(String)
    case seedPromotionFailed
    case pdkAssetMissing(String)
    case prerequisiteFacetMissing(String)
    case importRegistrationMissing
    case planningActionMissing
    case candidateNotCommitted
    case candidateRevisionDiffMissing
    case candidateChangedProtectedReference
    case dftFacetMissing
    case invalidRequirement
    case conflictingVerificationStageContract(String)
    case verificationArtifactSetIncomplete
    case promotionDidNotAdvanceMain
    case retentionRejected(String)
    case retentionOutcomeUnresolved
    case qualificationRecordMissing
    case qualificationScopeInvalid
    case signoffBundleNotReady
}
