import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import LayoutIO
import ReleaseCore
import Testing
import ToolQualification
@testable import Xcircuite

@Suite("Agent loop lineage")
struct XcircuiteAgentLoopLineageTests {
    @Test("auditor verifies every exact planning-to-release edge")
    func auditorVerifiesCompleteLineage() async throws {
        let fixture = try await AgentLoopLineageFixture()

        let verification = try await fixture.auditor.audit(
            lineageArtifact: fixture.lineageArtifact
        )

        let expectedIdentities = Set(
            ([fixture.lineageArtifact] + fixture.lineage.artifacts.all)
                .map(\.reference.id)
        )
        #expect(verification.lineage == fixture.lineage)
        #expect(verification.verifiedArtifactIdentities == expectedIdentities)
        #expect(verification.qualificationState == .behaviorallyVerified)

        let snapshot = try XcircuiteActionDomainSnapshotBuilder(
            operationRegistry: fixture.operationRegistry
        ).snapshot(
            runID: "lineage-readiness",
            generatedAt: "2026-08-09T00:00:00Z"
        )
        let report = XcircuitePlatformCapabilityReadinessAssessor().assess(
            actionDomainSnapshot: snapshot,
            testEvidence: [],
            agentLoopLineageVerifications: [verification]
        )
        let milestone = try #require(report.milestones.first {
            $0.milestoneID == "agent-operable-design-loop"
        })

        #expect(report.summary.verifiedAgentLoopLineageCount == 1)
        #expect(report.agentLoopLineages.map(\.lineageID) == [fixture.lineage.lineageID])
        #expect(!milestone.diagnostics.contains {
            $0.code.hasPrefix("agent-loop-lineage-")
        })
        #expect(milestone.status == .failed)
        #expect(milestone.diagnostics.filter {
            $0.code == "agent-loop-acceptance-corpus-missing"
        }.count == 2)
    }

    @Test("readiness rejects an audited corpus with incomplete stage coverage")
    func readinessRejectsIncompleteAcceptanceCorpus() async throws {
        let fixture = try await AgentLoopLineageFixture(
            runID: "sky130A-open-reference-v1"
        )
        let verification = try await fixture.auditor.audit(
            lineageArtifact: fixture.lineageArtifact
        )
        let snapshot = try XcircuiteActionDomainSnapshotBuilder(
            operationRegistry: fixture.operationRegistry
        ).snapshot(
            runID: "incomplete-corpus-readiness",
            generatedAt: "2026-08-10T00:00:00Z"
        )

        let report = XcircuitePlatformCapabilityReadinessAssessor().assess(
            actionDomainSnapshot: snapshot,
            testEvidence: [],
            agentLoopLineageVerifications: [verification]
        )
        let milestone = try #require(report.milestones.first {
            $0.milestoneID == "agent-operable-design-loop"
        })

        #expect(report.summary.verifiedAgentLoopLineageCount == 1)
        #expect(milestone.status == .failed)
        #expect(milestone.diagnostics.contains {
            $0.code == "agent-loop-acceptance-stage-coverage-incomplete"
                && $0.message.contains("sky130A-open-reference-v1")
                && $0.message.contains("signoff.lvs")
        })
        #expect(milestone.diagnostics.contains {
            $0.code == "agent-loop-acceptance-corpus-missing"
                && $0.message.contains("sky130A-open-reference-dft-v1")
        })
    }

    @Test("readiness accepts exactly one complete lineage for each required corpus")
    func readinessAcceptsCompleteAcceptanceCorpora() async throws {
        let openReference = try await AgentLoopLineageFixture(
            runID: "sky130A-open-reference-v1",
            verificationStageIDs: [
                "logic.synthesize",
                "simulation.core-spice",
                "drc.native",
                "signoff.lvs",
                "pex.extract",
                "timing.sta",
                "electrical-signoff",
            ],
            stageThenImportStageID: "layout.command"
        )
        let dftReference = try await AgentLoopLineageFixture(
            runID: "sky130A-open-reference-dft-v1",
            verificationStageIDs: [
                "rtl.lint",
                "logic.synthesize",
                "logic.equivalence",
                "dft.oracle-correlation",
                "physical.review",
                "timing.sta",
            ]
        )
        let verifications = [
            try await openReference.auditor.audit(
                lineageArtifact: openReference.lineageArtifact
            ),
            try await dftReference.auditor.audit(
                lineageArtifact: dftReference.lineageArtifact
            ),
        ]
        let readinessRegistry = try XcircuiteOperationRegistry(
            stageRegistrations: Array(Set(
                openReference.operationRegistry.stageRegistrations
                    + dftReference.operationRegistry.stageRegistrations
            )),
            mutationRegistrations:
                openReference.operationRegistry.mutationRegistrations
                    + dftReference.operationRegistry.mutationRegistrations,
            stageThenImportRegistrations:
                openReference.operationRegistry.stageThenImportRegistrations
                    + dftReference.operationRegistry.stageThenImportRegistrations,
            behavioralEvidence:
                openReference.operationRegistry.behavioralEvidence
                    + dftReference.operationRegistry.behavioralEvidence,
            productionQualifications: [],
            blockers: []
        )
        let snapshot = try XcircuiteActionDomainSnapshotBuilder(
            operationRegistry: readinessRegistry
        ).snapshot(
            runID: "complete-corpus-readiness",
            generatedAt: "2026-08-10T00:00:00Z"
        )

        let report = XcircuitePlatformCapabilityReadinessAssessor().assess(
            actionDomainSnapshot: snapshot,
            testEvidence: [],
            agentLoopLineageVerifications: verifications
        )
        let milestone = try #require(report.milestones.first {
            $0.milestoneID == "agent-operable-design-loop"
        })

        #expect(report.summary.verifiedAgentLoopLineageCount == 2)
        let diagnosticCodes = Set(milestone.diagnostics.map(\.code))
        #expect(!diagnosticCodes.contains("agent-loop-acceptance-corpus-missing"))
        #expect(!diagnosticCodes.contains("agent-loop-acceptance-corpus-ambiguous"))
        #expect(
            !diagnosticCodes.contains(
                "agent-loop-acceptance-stage-coverage-incomplete"
            )
        )
    }

    @Test("auditor recomputes the semantic dependency graph digest")
    func auditorRejectsNoncanonicalSemanticGraphDigest() async throws {
        let fixture = try await AgentLoopLineageFixture(
            tamperSemanticGraphDigest: true
        )

        do {
            _ = try await fixture.auditor.audit(
                lineageArtifact: fixture.lineageArtifact
            )
            Issue.record("A noncanonical semantic graph digest was accepted.")
        } catch XcircuiteAgentLoopLineageValidationError
            .dependencyResolutionInvalid(let reason) {
            #expect(reason.contains("semantic graph"))
        } catch {
            Issue.record("Unexpected semantic graph error: \(error)")
        }
    }

    @Test("auditor verifies exact artifact dependency evidence")
    func auditorVerifiesArtifactDependencyEvidence() async throws {
        let fixture = try await AgentLoopLineageFixture(
            includeArtifactDependency: true
        )

        let verification = try await fixture.auditor.audit(
            lineageArtifact: fixture.lineageArtifact
        )

        #expect(verification.lineage.dependencyGraph.edges.count == 1)
        #expect(
            verification.lineage.dependencyResolutionEvidence.artifacts.count
                == 1
        )
        #expect(
            verification.lineage.artifacts.dependencyVerificationArtifacts
                .count == 1
        )
    }

    @Test("auditor rejects omitted dependency interface evidence")
    func auditorRejectsOmittedDependencyInterfaceEvidence() async throws {
        let fixture = try await AgentLoopLineageFixture(
            includeArtifactDependency: true,
            omitDependencyVerificationArtifact: true
        )

        do {
            _ = try await fixture.auditor.audit(
                lineageArtifact: fixture.lineageArtifact
            )
            Issue.record("Omitted dependency interface evidence was accepted.")
        } catch XcircuiteAgentLoopLineageValidationError
            .dependencyResolutionInvalid(let reason) {
            #expect(reason.contains("verification evidence"))
        } catch {
            Issue.record("Unexpected dependency evidence error: \(error)")
        }
    }

    @Test("auditor rejects omitted exact dependency content")
    func auditorRejectsOmittedDependencyContent() async throws {
        let fixture = try await AgentLoopLineageFixture(
            includeArtifactDependency: true,
            omitDependencyContentArtifact: true
        )

        do {
            _ = try await fixture.auditor.audit(
                lineageArtifact: fixture.lineageArtifact
            )
            Issue.record("Omitted exact dependency content was accepted.")
        } catch XcircuiteAgentLoopLineageValidationError
            .dependencyResolutionInvalid(let reason) {
            #expect(reason.contains("dependency content"))
        } catch {
            Issue.record("Unexpected dependency content error: \(error)")
        }
    }

    @Test("auditor rejects a missing retained verification edge")
    func auditorRejectsMissingVerificationArtifact() async throws {
        let fixture = try await AgentLoopLineageFixture(
            omitRawEvidenceBinding: true
        )

        do {
            _ = try await fixture.auditor.audit(
                lineageArtifact: fixture.lineageArtifact
            )
            Issue.record("A missing raw-evidence binding must be rejected.")
        } catch let error as XcircuiteAgentLoopLineageValidationError {
            #expect(error == .mismatch("verificationArtifacts"))
        } catch {
            Issue.record("Unexpected error: \(String(reflecting: error))")
        }
    }

    @Test("auditor accepts one retained availability for content shared by stages")
    func auditorAcceptsSharedVerificationContentIdentity() async throws {
        let fixture = try await AgentLoopLineageFixture(
            verificationStageIDs: ["drc.native", "signoff.lvs"]
        )

        let resultReferences = fixture.lineage.verificationEvidence.stageEvidence
            .map(\.result)
        let rawEvidenceReferences = fixture.lineage.verificationEvidence.stageEvidence
            .flatMap(\.rawEvidence)
        #expect(Set(resultReferences).count == 1)
        #expect(Set(rawEvidenceReferences).count == 1)
        #expect(fixture.lineage.artifacts.verificationArtifacts.count == 2)

        let verification = try await fixture.auditor.audit(
            lineageArtifact: fixture.lineageArtifact
        )

        #expect(verification.lineage == fixture.lineage)
    }

    @Test("auditor verifies the exact stage-then-import edge")
    func auditorVerifiesStageThenImportEdge() async throws {
        let fixture = try await AgentLoopLineageFixture(
            stageThenImportStageID: "layout.command"
        )

        let verification = try await fixture.auditor.audit(
            lineageArtifact: fixture.lineageArtifact
        )

        #expect(verification.lineage.importStageResult?.result.stageID == "layout.command")
        #expect(
            verification.lineage.artifacts.importStageResult?.logicalID
                == "layout.command-result"
        )
        #expect(
            verification.lineage.artifacts.importStageArtifacts
                == verification.lineage.importStageResult?.result.artifacts
        )
    }

    @Test("stage-then-import lineage rejects missing import evidence")
    func auditorRejectsMissingStageThenImportEdge() async throws {
        let fixture = try await AgentLoopLineageFixture(
            stageThenImportStageID: "layout.command",
            omitImportStageResult: true
        )

        await #expect(
            throws: XcircuiteAgentLoopLineageValidationError
                .mismatch("importStageResult.required")
        ) {
            _ = try await fixture.auditor.audit(
                lineageArtifact: fixture.lineageArtifact
            )
        }
    }

    @Test("regular mutation lineage rejects an import stage result")
    func auditorRejectsUnexpectedImportStageEdge() async throws {
        let fixture = try await AgentLoopLineageFixture(
            attachUnexpectedImportStageResult: true
        )

        await #expect(
            throws: XcircuiteAgentLoopLineageValidationError
                .mismatch("importStageResult.unexpected")
        ) {
            _ = try await fixture.auditor.audit(
                lineageArtifact: fixture.lineageArtifact
            )
        }
    }

    @Test("auditor rejects tampered retained import stage bytes")
    func auditorRejectsTamperedImportStageResult() async throws {
        let fixture = try await AgentLoopLineageFixture(
            stageThenImportStageID: "layout.command",
            tamperImportStageResult: true
        )

        do {
            _ = try await fixture.auditor.audit(
                lineageArtifact: fixture.lineageArtifact
            )
            Issue.record("Tampered import stage evidence was accepted.")
        } catch let error as XcircuiteAgentLoopLineageValidationError {
            guard case let .artifactReadFailed(role, _) = error else {
                Issue.record("Unexpected import evidence error: \(error)")
                return
            }
            #expect(role == "importStageResult")
        }
    }

    @Test("auditor rejects a missing terminal import source run")
    func auditorRejectsMissingImportSourceRun() async throws {
        let fixture = try await AgentLoopLineageFixture(
            stageThenImportStageID: "layout.command",
            omitImportSourceManifest: true
        )

        do {
            _ = try await fixture.auditor.audit(
                lineageArtifact: fixture.lineageArtifact
            )
            Issue.record("A missing import source run was accepted.")
        } catch let error as XcircuiteAgentLoopLineageValidationError {
            guard case let .artifactReadFailed(role, _) = error else {
                Issue.record("Unexpected import source error: \(error)")
                return
            }
            #expect(role == "importSourceRun")
        }
    }

    @Test("release must retain the import stage and referenced artifacts")
    func auditorRejectsUnretainedImportStageEvidence() async throws {
        let fixture = try await AgentLoopLineageFixture(
            stageThenImportStageID: "layout.command",
            omitImportStageFromRelease: true
        )

        await #expect(
            throws: XcircuiteAgentLoopLineageValidationError.self
        ) {
            _ = try await fixture.auditor.audit(
                lineageArtifact: fixture.lineageArtifact
            )
        }
    }

    @Test("auditor rejects a revision diff for another candidate")
    func auditorRejectsMismatchedRevisionDiff() async throws {
        let fixture = try await AgentLoopLineageFixture(
            mismatchRevisionDiff: true
        )

        do {
            _ = try await fixture.auditor.audit(
                lineageArtifact: fixture.lineageArtifact
            )
            Issue.record("A revision diff for another candidate was accepted.")
        } catch let error as XcircuiteAgentLoopLineageValidationError {
            #expect(error == .mismatch("revisionDiff.toRevision"))
        }
    }

    @Test("auditor rejects dependency resolution omitted from release retention")
    func auditorRejectsUnretainedDependencyResolution() async throws {
        let fixture = try await AgentLoopLineageFixture(
            omitDependencyResolutionFromRelease: true
        )

        do {
            _ = try await fixture.auditor.audit(
                lineageArtifact: fixture.lineageArtifact
            )
            Issue.record(
                "Unretained dependency resolution must not satisfy lineage readiness."
            )
        } catch let error as XcircuiteAgentLoopLineageValidationError {
            guard case .releaseContentMissing(let artifactID) = error else {
                Issue.record("Expected release retention failure, received \(error).")
                return
            }
            #expect(
                artifactID
                    == fixture.lineage.artifacts.dependencyGraph.reference.id
                    || artifactID
                        == fixture.lineage.artifacts
                            .dependencyResolutionEvidence.reference.id
            )
        }
    }

    @Test("readiness rejects lineage from a different registry projection")
    func readinessRejectsRegistryProjectionMismatch() async throws {
        let fixture = try await AgentLoopLineageFixture()
        let verification = try await fixture.auditor.audit(
            lineageArtifact: fixture.lineageArtifact
        )
        let unrelatedSnapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "lineage-registry-mismatch",
            generatedAt: "2026-08-09T00:00:00Z"
        )

        let report = XcircuitePlatformCapabilityReadinessAssessor().assess(
            actionDomainSnapshot: unrelatedSnapshot,
            testEvidence: [],
            agentLoopLineageVerifications: [verification]
        )

        #expect(report.summary.verifiedAgentLoopLineageCount == 0)
        #expect(report.agentLoopLineages.isEmpty)
        #expect(report.diagnostics.contains {
            $0.code == "agent-loop-lineage-registry-projection-mismatch"
        })
    }

    @Test("auditor rejects bytes that do not match retained content identity")
    func auditorRejectsTamperedArtifactContent() async throws {
        let fixture = try await AgentLoopLineageFixture(
            tamperSourceArtifact: true
        )

        do {
            _ = try await fixture.auditor.audit(
                lineageArtifact: fixture.lineageArtifact
            )
            Issue.record("Tampered lineage content must be rejected.")
        } catch let error as XcircuiteAgentLoopLineageValidationError {
            guard case let .artifactReadFailed(role, reason) = error else {
                Issue.record("Expected artifact integrity failure, received \(error).")
                return
            }
            #expect(role == "source")
            #expect(reason.contains("artifactDigestMismatch"))
        }
    }

    @Test("auditor rejects approval that reviews a different candidate artifact")
    func auditorRejectsApprovalEvidenceMismatch() async throws {
        let fixture = try await AgentLoopLineageFixture(
            mismatchApprovalEvidence: true
        )

        do {
            _ = try await fixture.auditor.audit(
                lineageArtifact: fixture.lineageArtifact
            )
            Issue.record("Approval for different evidence must be rejected.")
        } catch let error as XcircuiteAgentLoopLineageValidationError {
            guard case let .approvalArtifactInvalid(logicalID, reason) = error else {
                Issue.record("Expected approval validation failure, received \(error).")
                return
            }
            #expect(logicalID == "human-approval")
            #expect(reason.contains("exact candidate evidence"))
        }
    }

    @Test("auditor rejects approval that reviews a different design diff")
    func auditorRejectsApprovalDesignDiffMismatch() async throws {
        let fixture = try await AgentLoopLineageFixture(
            mismatchApprovalDesignDiff: true
        )

        do {
            _ = try await fixture.auditor.audit(
                lineageArtifact: fixture.lineageArtifact
            )
            Issue.record("Approval for a different design diff must be rejected.")
        } catch let error as XcircuiteAgentLoopLineageValidationError {
            guard case let .approvalArtifactInvalid(logicalID, reason) = error else {
                Issue.record("Expected approval validation failure, received \(error).")
                return
            }
            #expect(logicalID == "human-approval")
            #expect(reason.contains("exact candidate evidence"))
        }
    }

    @Test("auditor rejects untyped qualification payload")
    func auditorRejectsUntypedQualificationPayload() async throws {
        let fixture = try await AgentLoopLineageFixture(
            invalidQualificationRecord: true
        )

        do {
            _ = try await fixture.auditor.audit(
                lineageArtifact: fixture.lineageArtifact
            )
            Issue.record("Untyped qualification content must be rejected.")
        } catch let error as XcircuiteAgentLoopLineageValidationError {
            guard case let .qualificationArtifactInvalid(logicalID, reason) = error else {
                Issue.record("Expected qualification failure, received \(error).")
                return
            }
            #expect(logicalID == "tool-qualification-record")
            #expect(reason.contains("canonical ToolQualificationRecord"))
        }
    }

    @Test("assembler joins owner outputs into one immutable lineage artifact")
    func assemblerPersistsCompleteOwnerOutputLineage() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "agent-loop-lineage-assembly-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer {
            do {
                try FileManager.default.removeItem(at: root)
            } catch {
                Issue.record("Failed to remove lineage assembly fixture: \(error)")
            }
        }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let fixture = try await AgentLoopLineageFixture(
            artifactRootID: store.artifactRootID,
            sourceArtifactRole: .input,
            stageThenImportStageID: "layout.command"
        )
        try materialize(
            fixture.artifactContents,
            under: root,
            expectedRootID: store.artifactRootID
        )
        _ = try await prepareTestRun(
            runID: fixture.lineage.runID,
            store: store
        )
        let expected = fixture.lineage
        let retainedImportStageResult = expected.importStageResult
        let input = XcircuiteAgentLoopLineageAssemblyInput(
            lineageID: expected.lineageID,
            resolvedEditContext: try XcircuiteResolvedDesignEditContext(
                dependencyGraph: expected.dependencyGraph,
                resolutionEvidence: expected.dependencyResolutionEvidence,
                editScope: expected.candidatePlan.editScope
            ),
            dependencyArtifacts: XcircuiteWorkspaceDependencyArtifacts(
                graph: expected.artifacts.dependencyGraph,
                resolutionEvidence: expected.artifacts.dependencyResolutionEvidence
            ),
            dependencyContentArtifacts: expected.artifacts
                .dependencyContentArtifacts,
            dependencyVerificationArtifacts: expected.artifacts
                .dependencyVerificationArtifacts,
            planningProblem: expected.planningProblem,
            planningProblemArtifact: expected.artifacts.planningProblem,
            candidatePlan: expected.candidatePlan,
            candidatePlanArtifact: expected.artifacts.candidatePlan,
            candidateMutation: XcircuiteCandidateMutationExecution(
                mutationPlan: expected.mutationPlan,
                commitExecution: expected.commitExecution,
                revisionDiff: expected.revisionDiff,
                importStageResult: retainedImportStageResult
            ),
            candidateMutationArtifacts: XcircuiteCandidateMutationExecutionArtifacts(
                mutationPlan: expected.artifacts.mutationPlan,
                commitExecution: expected.artifacts.commitExecution,
                revisionDiff: expected.artifacts.revisionDiff,
                importStageEvidence: expected.artifacts.importStageEvidence,
                importStageResult: expected.artifacts.importStageResult,
                importStageArtifacts: expected.artifacts.importStageArtifacts
            ),
            verificationEvidence: expected.verificationEvidence,
            verificationEvidenceArtifact: expected.artifacts.verificationEvidence,
            promotionDecision: expected.promotionDecision,
            promotionAuthorization: expected.promotionAuthorization,
            promotionPolicyArtifacts: XcircuiteCandidatePromotionPolicyArtifacts(
                decision: expected.artifacts.promotionDecision,
                authorization: expected.artifacts.promotionAuthorization
            ),
            approvalArtifacts: expected.artifacts.approvalArtifacts,
            releaseApprovalArtifacts: expected.artifacts.releaseApprovalArtifacts,
            verificationArtifacts: expected.artifacts.verificationArtifacts,
            qualificationRecords: expected.artifacts.qualificationRecords,
            qualificationEvidenceArtifacts: expected.artifacts.qualificationEvidenceArtifacts,
            promotionExecution: XcircuiteCandidatePromotionExecution(
                record: expected.promotionRecord,
                artifact: expected.artifacts.promotionRecord
            ),
            releaseBundle: expected.releaseBundle,
            releaseBundleArtifact: expected.artifacts.releaseBundle
        )

        let result = try await DefaultXcircuiteAgentLoopLineageAssembler(
            workspaceStore: store,
            operationRegistry: fixture.operationRegistry
        ).assembleAndPersist(input)

        let retained = try await store.readJSON(
            XcircuiteAgentLoopLineage.self,
            from: result.artifact
        )
        #expect(result.lineage == expected)
        #expect(retained == expected)
        let ledger = try await store.loadRunLedger(runID: expected.runID)
        let captureAction = try #require(ledger.actions.first {
            $0.actionKind == "agentLoop.captureExternalInputs"
        })
        let lineageAction = try #require(ledger.actions.first {
            $0.actionKind == "agentLoop.retainLineage"
        })
        let exactInputReferences = Set(expected.artifacts.all.map(\.reference))
        #expect(Set(captureAction.inputs) == exactInputReferences)
        #expect(captureAction.outputs.isEmpty)
        #expect(Set(lineageAction.inputs) == exactInputReferences)
        #expect(lineageAction.outputs == [result.artifact.reference])
    }

    @Test("assembler rejects an unregistered operation before publication")
    func assemblerRejectsUnregisteredOperationBeforePersistence() async throws {
        let fixture = try await AgentLoopLineageFixture()
        let root = FileManager.default.temporaryDirectory.appending(
            path: "agent-loop-lineage-unregistered-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer {
            do {
                try FileManager.default.removeItem(at: root)
            } catch {
                Issue.record("Failed to remove unregistered lineage fixture: \(error)")
            }
        }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let expected = fixture.lineage
        let input = XcircuiteAgentLoopLineageAssemblyInput(
            lineageID: expected.lineageID,
            resolvedEditContext: try XcircuiteResolvedDesignEditContext(
                dependencyGraph: expected.dependencyGraph,
                resolutionEvidence: expected.dependencyResolutionEvidence,
                editScope: expected.candidatePlan.editScope
            ),
            dependencyArtifacts: XcircuiteWorkspaceDependencyArtifacts(
                graph: expected.artifacts.dependencyGraph,
                resolutionEvidence: expected.artifacts.dependencyResolutionEvidence
            ),
            dependencyContentArtifacts: expected.artifacts
                .dependencyContentArtifacts,
            dependencyVerificationArtifacts: expected.artifacts
                .dependencyVerificationArtifacts,
            planningProblem: expected.planningProblem,
            planningProblemArtifact: expected.artifacts.planningProblem,
            candidatePlan: expected.candidatePlan,
            candidatePlanArtifact: expected.artifacts.candidatePlan,
            candidateMutation: XcircuiteCandidateMutationExecution(
                mutationPlan: expected.mutationPlan,
                commitExecution: expected.commitExecution,
                revisionDiff: expected.revisionDiff
            ),
            candidateMutationArtifacts: XcircuiteCandidateMutationExecutionArtifacts(
                mutationPlan: expected.artifacts.mutationPlan,
                commitExecution: expected.artifacts.commitExecution,
                revisionDiff: expected.artifacts.revisionDiff
            ),
            verificationEvidence: expected.verificationEvidence,
            verificationEvidenceArtifact: expected.artifacts.verificationEvidence,
            promotionDecision: expected.promotionDecision,
            promotionAuthorization: expected.promotionAuthorization,
            promotionPolicyArtifacts: XcircuiteCandidatePromotionPolicyArtifacts(
                decision: expected.artifacts.promotionDecision,
                authorization: expected.artifacts.promotionAuthorization
            ),
            approvalArtifacts: expected.artifacts.approvalArtifacts,
            releaseApprovalArtifacts: expected.artifacts.releaseApprovalArtifacts,
            verificationArtifacts: expected.artifacts.verificationArtifacts,
            qualificationRecords: expected.artifacts.qualificationRecords,
            qualificationEvidenceArtifacts: expected.artifacts.qualificationEvidenceArtifacts,
            promotionExecution: XcircuiteCandidatePromotionExecution(
                record: expected.promotionRecord,
                artifact: expected.artifacts.promotionRecord
            ),
            releaseBundle: expected.releaseBundle,
            releaseBundleArtifact: expected.artifacts.releaseBundle
        )

        await #expect(
            throws: XcircuiteAgentLoopLineageAssemblyError.operationNotRegistered(
                expected.candidatePlan.operationKey
            )
        ) {
            _ = try await DefaultXcircuiteAgentLoopLineageAssembler(
                workspaceStore: store,
                operationRegistry: .empty
            ).assembleAndPersist(input)
        }
        #expect(!(try await store.workspaceItemExists(at: ".xcircuite/runs")))
    }

    private func materialize(
        _ contents: [FlowArtifactBinding: Data],
        under projectRoot: URL,
        expectedRootID: ArtifactRootID
    ) throws {
        for (binding, data) in contents {
            guard case .local(_, let rootID, let relativePath) = binding.availability,
                  rootID == expectedRootID else {
                throw LineageFixtureError.artifactRootMismatch(binding.logicalID)
            }
            let destination = projectRoot.appending(
                path: relativePath.stringValue
            )
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: destination, options: [.atomic])
        }
    }
}

private struct AgentLoopLineageFixture {
    let operationRegistry: XcircuiteOperationRegistry
    let lineage: XcircuiteAgentLoopLineage
    let lineageArtifact: FlowArtifactBinding
    let auditor: XcircuiteAgentLoopLineageAuditor
    let artifactContents: [FlowArtifactBinding: Data]

    init(
        artifactRootID: ArtifactRootID? = nil,
        runID: String = "agent-loop-lineage-run",
        sourceArtifactRole: ArtifactRole = .output,
        verificationStageIDs: [String] = ["drc.native"],
        omitRawEvidenceBinding: Bool = false,
        omitDependencyResolutionFromRelease: Bool = false,
        tamperSourceArtifact: Bool = false,
        tamperSemanticGraphDigest: Bool = false,
        includeArtifactDependency: Bool = false,
        omitDependencyContentArtifact: Bool = false,
        omitDependencyVerificationArtifact: Bool = false,
        mismatchApprovalEvidence: Bool = false,
        mismatchApprovalDesignDiff: Bool = false,
        mismatchRevisionDiff: Bool = false,
        invalidQualificationRecord: Bool = false,
        stageThenImportStageID: String? = nil,
        omitImportStageResult: Bool = false,
        attachUnexpectedImportStageResult: Bool = false,
        tamperImportStageResult: Bool = false,
        omitImportSourceManifest: Bool = false,
        omitImportStageFromRelease: Bool = false
    ) async throws {
        guard !verificationStageIDs.isEmpty else {
            throw LineageFixtureError.verificationStageMissing
        }
        guard Set(verificationStageIDs).count == verificationStageIDs.count else {
            throw LineageFixtureError.duplicateVerificationStage
        }
        let operationKey = if let stageThenImportStageID {
            XcircuiteOperationKey(
                domainID: "design-database-stage-import",
                operationID: stageThenImportStageID
            )
        } else {
            XcircuiteOperationKey(
                domainID: "layout-edit",
                operationID: "layout.add-rect"
            )
        }
        let orderedStageIDs = Array(Set(verificationStageIDs)).sorted()
        let verificationRequirements = orderedStageIDs.map { stageID in
            let logicalPrefix = stageID.replacingOccurrences(of: ".", with: "-")
            return XcircuiteVerificationRequirement(
                requirementID: "\(logicalPrefix)-verification",
                kind: .flowStage,
                stageID: stageID,
                requiredEvidenceType: "\(logicalPrefix)-evidence",
                canonicalResultLogicalID: "\(logicalPrefix)-stage-result",
                attestationLogicalID: "\(logicalPrefix)-candidate-attestation"
            )
        }
        let mutationRegistration: XcircuiteMutationRegistration?
        let stageImportRegistration: XcircuiteStageThenImportRegistration?
        let operationRegistration: XcircuiteOperationRegistration
        let inputSchemaID: String
        if stageThenImportStageID != nil {
            let spec = XcircuiteFlowStageExecutorSpec.layoutCommand(
                XcircuiteFlowStageExecutorSpec.LayoutCommand(
                    stageID: operationKey.operationID,
                    requestPath: "requests/layout-command.json",
                    standardLayoutExports: [
                        LayoutCommandStandardLayoutExportSpec(
                            artifactID: "imported-standard-layout",
                            format: .gds,
                            technologyInput: .path("technology.json")
                        ),
                    ]
                )
            )
            let registration = XcircuiteStageThenImportRegistration(
                domainID: operationKey.domainID,
                handlerVersion: "1",
                handlerIdentity: "tests.stage-then-import",
                spec: spec,
                inputSchemaID: "stage-import.test.v1",
                targetFacetIDs: [try DesignFacetID(rawValue: "layout")],
                requiredVerification: verificationRequirements,
                importPlanner: LineageImportPlanner(),
                proposer: LineageActionProposer()
            )
            mutationRegistration = nil
            stageImportRegistration = registration
            operationRegistration = registration.registration
            inputSchemaID = registration.inputSchemaID
        } else {
            let registration = XcircuiteMutationRegistration(
                domainID: operationKey.domainID,
                operationID: operationKey.operationID,
                handlerVersion: "1",
                handlerIdentity: "tests.layout-add-rect",
                inputSchemaID: "layout.add-rect.v1",
                targetFacetIDs: [try DesignFacetID(rawValue: "layout")],
                requiredVerification: verificationRequirements,
                compiler: LineageMutationCompiler(),
                proposer: LineageActionProposer()
            )
            mutationRegistration = registration
            stageImportRegistration = nil
            operationRegistration = registration.registration
            inputSchemaID = registration.inputSchemaID
        }
        var artifacts = try LineageArtifactBuilder(rootID: artifactRootID)
        let behavioralExecutionArtifact = try artifacts.store(
            logicalID: "mutation-behavior-execution",
            data: Data(#"{"executed":1,"failed":0,"status":"passed"}"#.utf8)
        )
        let behavioralEvidenceArtifact = try artifacts.store(
            logicalID: "mutation-behavior-evidence",
            value: XcircuiteOperationBehavioralEvidence(
                operationKey: operationKey,
                handlerVersion: operationRegistration.handlerVersion,
                handlerIdentity: operationRegistration.handlerIdentity,
                suiteID: "layout-add-rect-behavior",
                executionID: "layout-add-rect-behavior-2026-08-09",
                outcome: .passed,
                executedAt: Date(timeIntervalSince1970: 800),
                executionEvidence: [behavioralExecutionArtifact]
            )
        )
        let verifiedBehavior = try await XcircuiteOperationReadinessEvidenceVerifier(
            reader: InMemoryLineageArtifactReader(contents: artifacts.contents)
        ).verifyBehavioralEvidence(
            behavioralEvidenceArtifact,
            for: operationRegistration,
            maximumArtifactByteCount: 1_048_576
        )
        let registry = try XcircuiteOperationRegistry(
            mutationRegistrations: [mutationRegistration].compactMap { $0 },
            stageThenImportRegistrations: [stageImportRegistration]
                .compactMap { $0 },
            behavioralEvidence: [verifiedBehavior]
        )

        let databaseID = try DesignDatabaseID(high: 1, low: 10)
        let baseRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 1, low: 11)
        )
        let candidateRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 1, low: 12)
        )
        let mutationPlanDigest = try Self.digest(4)
        let requestDigest = try Self.digest(5)
        let designSchemaBundleDigest = try Self.digest(6)
        let rootStateDigest = try Self.digest(16)
        let operationID = try DesignDatabaseOperationID(
            rawValue: "lineage-candidate-commit"
        )
        let authorizationSubjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: 1,
            low: 13
        )
        let operation = DesignDatabaseOperationReference(
            databaseID: databaseID,
            authorizationSubjectScopeID: authorizationSubjectScopeID,
            operationID: operationID
        )
        let targetMountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let dependencyContentArtifacts: [FlowArtifactBinding]
        let allDependencyVerificationArtifacts: [FlowArtifactBinding]
        let dependencyLock: DesignDependencyLock
        let semanticIdentity: DesignSemanticDependencyGraphIdentity
        let graphNodes: [ResolvedDesignDependencyGraph.Node]
        let graphEdges: [ResolvedDesignDependencyGraph.Edge]
        let resolutionArtifactRecords: [
            DesignDependencyResolutionEvidence.ArtifactRecord
        ]
        let retentionRecords: [
            DesignDependencyResolutionEvidence.RetentionRecord
        ]
        let interfaceRecords: [
            DesignDependencyResolutionEvidence.InterfaceRecord
        ]
        let rootNode = try ResolvedDesignDependencyGraph.Node(
            nodeID: "database:design:base",
            semanticRole: "root-design",
            target: .databaseRevision(
                revision: baseRevision,
                stateDigest: rootStateDigest,
                designSchemaBundleDigest: designSchemaBundleDigest
            )
        )
        if includeArtifactDependency {
            let dependencyContent = try artifacts.store(
                logicalID: "dependency-model-content",
                data: Data("exact-device-model".utf8)
            )
            let interfaceEvidence = try artifacts.store(
                logicalID: "dependency-interface-evidence",
                data: Data("verified-device-model-interface".utf8),
                kind: .evidence
            )
            let interfaceDigest = try Self.digest(17)
            let entry = try DesignDependencyLockEntry(
                dependencyID: DesignDependencyID(rawValue: "device-model"),
                semanticRole: "device-model",
                target: .artifactContent(dependencyContent.reference.id),
                interfaceDigest: interfaceDigest,
                retentionContractIdentity: "not-required"
            )
            dependencyLock = try DesignDependencyLock(entries: [entry])
            semanticIdentity = try DesignSemanticDependencyGraphIdentity(
                nodes: [
                    DesignSemanticDependencyGraphIdentity.Node(
                        target: entry.target
                    ),
                ],
                edges: [
                    DesignSemanticDependencyGraphIdentity.Edge(
                        source: .root,
                        dependency: entry
                    ),
                ]
            )
            let artifactNodeID = "artifact:\(dependencyContent.reference.id.description)"
            graphNodes = [
                rootNode,
                try ResolvedDesignDependencyGraph.Node(
                    nodeID: artifactNodeID,
                    semanticRole: "artifact-dependency",
                    target: .artifact(dependencyContent.reference.id)
                ),
            ]
            graphEdges = [
                try ResolvedDesignDependencyGraph.Edge(
                    dependencyID: entry.dependencyID,
                    sourceNodeID: rootNode.nodeID,
                    targetNodeID: artifactNodeID,
                    semanticRole: entry.semanticRole,
                    interfaceDigest: entry.interfaceDigest,
                    retentionContractIdentity: entry.retentionContractIdentity
                ),
            ]
            let sessionIdentity = try ArtifactAccessSessionIdentity(
                rawValue: "lineage-dependency-model-verification"
            )
            resolutionArtifactRecords = [
                try DesignDependencyResolutionEvidence.ArtifactRecord(
                    reference: dependencyContent.reference,
                    availability: dependencyContent.availability,
                    accessReceipt: ArtifactAccessReceipt(
                        observedArtifactID: dependencyContent.reference.id,
                        totalByteCount: dependencyContent.reference.byteCount,
                        cumulativeWork: ArtifactAccessWorkReport(
                            pageCount: 1,
                            workUnitCount: 1,
                            elapsedNanoseconds: 1
                        )
                    ),
                    terminationReceipt: ArtifactAccessTerminationReceipt(
                        sessionIdentity: sessionIdentity,
                        didReachTerminalPage: true
                    )
                ),
            ]
            retentionRecords = [
                try DesignDependencyResolutionEvidence.RetentionRecord(
                    sourceRevision: baseRevision,
                    dependencyID: entry.dependencyID,
                    target: entry.target,
                    contractIdentity: entry.retentionContractIdentity,
                    outcome: .notRequired
                ),
            ]
            interfaceRecords = [
                try DesignDependencyResolutionEvidence.InterfaceRecord(
                    sourceRevision: baseRevision,
                    dependencyID: entry.dependencyID,
                    target: entry.target,
                    interfaceDigest: entry.interfaceDigest,
                    verifierIdentity: "lineage-device-model-interface-verifier",
                    evidenceReference: interfaceEvidence.reference
                ),
            ]
            dependencyContentArtifacts = [dependencyContent]
            allDependencyVerificationArtifacts = [interfaceEvidence]
        } else {
            dependencyLock = try DesignDependencyLock(entries: [])
            semanticIdentity = try DesignSemanticDependencyGraphIdentity(
                nodes: [],
                edges: []
            )
            graphNodes = [rootNode]
            graphEdges = []
            resolutionArtifactRecords = []
            retentionRecords = []
            interfaceRecords = []
            dependencyContentArtifacts = []
            allDependencyVerificationArtifacts = []
        }
        let dependencyRootDigest = try DesignDependencyLockDigest.root(
            dependencyLock,
            using: SHA256ContentDigester()
        )
        let semanticGraphDigest = if tamperSemanticGraphDigest {
            try Self.digest(2)
        } else {
            try DesignSemanticDependencyGraphDigest.root(
                semanticIdentity,
                using: SHA256ContentDigester()
            )
        }
        let dependencyGraph = try ResolvedDesignDependencyGraph(
            rootRevision: baseRevision,
            rootNodeID: "database:design:base",
            dependencyRootDigest: dependencyRootDigest,
            semanticGraphDigest: semanticGraphDigest,
            nodes: graphNodes,
            edges: graphEdges
        )
        let dependencyGraphArtifact = try artifacts.store(
            logicalID: "resolved-dependency-graph",
            data: dependencyGraph.canonicalData()
        )
        let resolutionTimestamp = try ExecutionTimestamp(
            secondsSinceUnixEpoch: 850
        )
        let targetMount = try XcircuiteDesignDatabaseMount(
            mountID: targetMountID,
            alias: XcircuiteDatabaseMountAlias(rawValue: "design"),
            providerProfileID: XcircuiteDatabaseProviderProfileID(
                rawValue: "managed-local"
            ),
            availabilityReference: XcircuiteDesignDatabaseAvailabilityReference(
                namespace: "workspace",
                segments: ["lineage", "design"]
            ),
            expectedDatabaseID: databaseID,
            requestedAuthorization: DesignDatabaseAuthorizationGrantSet([
                .read,
                .proposeCandidate,
                .inspectOwnOperationOutcome,
            ]),
            requiredFeatureCapabilities: [],
            necessity: .required,
            cachePolicy: .providerOnly
        )
        let dependencyResolutionEvidence = try DesignDependencyResolutionEvidence(
            semanticGraphDigest: semanticGraphDigest,
            targetMountID: targetMountID,
            authorizationSubjectScopeID: authorizationSubjectScopeID,
            mounts: [
                DesignDependencyResolutionEvidence.MountRecord(
                    mount: targetMount,
                    outcome: .mounted(
                        exactRevisions: [baseRevision],
                        featureCapabilities: DesignCapabilitySet([]),
                        effectiveAuthorization: targetMount.requestedAuthorization
                    )
                ),
            ],
            artifacts: resolutionArtifactRecords,
            retentions: retentionRecords,
            interfaces: interfaceRecords,
            retentionVerification: .notRequired,
            budget: XcircuiteDependencyResolutionBudget(),
            accounting: .init(
                mountCount: 1,
                nodeCount: UInt64(graphNodes.count),
                edgeCount: UInt64(graphEdges.count),
                artifactRecords: resolutionArtifactRecords
            ),
            provenance: ExecutionProvenance(
                producer: ProducerIdentity(
                    kind: .library,
                    identifier: "XcircuiteWorkspaceRuntime",
                    version: "1"
                ),
                invocation: .inProcess(entryPoint: "lineage-fixture"),
                inputDesignRevision: baseRevision,
                startedAt: resolutionTimestamp,
                completedAt: resolutionTimestamp
            )
        )
        let dependencyResolutionEvidenceData = try dependencyResolutionEvidence
            .canonicalData()
        let resolutionEvidenceDigest = try SHA256ContentDigester().digest(
            data: dependencyResolutionEvidenceData
        )
        let dependencyResolutionEvidenceArtifact = try artifacts.store(
            logicalID: "dependency-resolution-evidence",
            data: dependencyResolutionEvidenceData
        )
        let scope = try XcircuiteDesignEditScope(
            targetMountID: targetMountID,
            databaseID: databaseID,
            baseRevision: baseRevision,
            dependencyRootDigest: dependencyRootDigest,
            semanticGraphDigest: semanticGraphDigest,
            resolutionEvidenceDigest: resolutionEvidenceDigest,
            operationID: operationID,
            budget: XcircuiteDesignEditBudget(
                maximumPayloadByteCount: 4_096,
                maximumPrimitiveMutationCount: 8,
                maximumValidationWorkUnitCount: 64
            )
        )

        let sourceData = Data(#"{"diagnosticID":"drc-1"}"#.utf8)
        let sourceArtifact = try artifacts.store(
            logicalID: "source-diagnostic",
            data: sourceData,
            role: sourceArtifactRole
        )
        let sourceReference = XcircuitePlanningReference(
            refID: "source-diagnostic",
            kind: inputSchemaID,
            artifactID: sourceArtifact.reference.id.description
        )
        let planningProblem = XcircuiteCircuitPlanningProblem(
            problemID: "lineage-problem",
            runID: runID,
            sourceRefs: [sourceReference],
            initialStateRefs: [sourceReference],
            objectives: [],
            constraints: [],
            actionDomainRefs: [operationKey.domainID],
            candidateActions: [
                XcircuitePlanningCandidateAction(
                    actionID: "layout-add-rect",
                    domainID: operationKey.domainID,
                    operationID: operationKey.operationID,
                    maturity: .implemented,
                    reason: "Resolve the retained diagnostic.",
                    sourceObjectiveIDs: [],
                    requiredInputRefs: [sourceReference.refID],
                    verificationGates: verificationRequirements.map(
                        \.requirementID
                    )
                ),
            ],
            costModel: XcircuitePlanningCostModel(
                strategy: "deterministic",
                terms: []
            ),
            verificationGates: verificationRequirements.map { requirement in
                XcircuitePlanningVerificationGate(
                    gateID: requirement.requirementID,
                    required: true,
                    description: "Run exact-revision \(requirement.stageID ?? "") verification."
                )
            },
            resumeContract: XcircuitePlanningResumeContract(
                mode: "exact-stage-result",
                requiredArtifacts: verificationRequirements.map(
                    \.requiredEvidenceType
                ),
                blockedStates: ["missing-evidence"]
            )
        )
        let planningProblemArtifact = try artifacts.store(
            logicalID: "planning-problem",
            value: planningProblem
        )
        let planningProblemReference = XcircuitePlanningReference(
            refID: "planning-problem",
            kind: "planning-problem",
            artifactID: planningProblemArtifact.reference.id.description
        )
        let candidatePlan = XcircuiteCandidatePlan(
            planID: "lineage-candidate-plan",
            problemID: planningProblem.problemID,
            runID: runID,
            sourceProblemRef: planningProblemReference,
            sourceReferences: [planningProblemReference, sourceReference],
            mutationInputArtifact: sourceArtifact,
            editScope: scope,
            operationKey: operationKey,
            handlerVersion: operationRegistration.handlerVersion,
            inputSchemaID: inputSchemaID,
            parameterHints: [:],
            verificationRequirements: verificationRequirements
        )
        let candidatePlanArtifact = try artifacts.store(
            logicalID: "candidate-plan",
            value: candidatePlan
        )
        let shouldCreateImportStageResult = stageThenImportStageID != nil
            || attachUnexpectedImportStageResult
        let importedStageArtifact: FlowArtifactBinding?
        let retainedImportStageResult: XcircuiteRetainedImportStageResult?
        let retainedImportStageEvidenceArtifact: FlowArtifactBinding?
        let retainedImportStageResultArtifact: FlowArtifactBinding?
        if shouldCreateImportStageResult {
            let importSourceRunID = "\(runID)-import-source"
            let importedArtifact = try artifacts.store(
                logicalID: "imported-stage-payload",
                data: Data(#"{"canonical":"stage-output"}"#.utf8)
            )
            let stageResult = FlowStageResult(
                stageID: operationKey.operationID,
                status: .succeeded,
                artifacts: [importedArtifact]
            )
            importedStageArtifact = importedArtifact
            let resultArtifact = try artifacts.store(
                logicalID: "\(operationKey.operationID)-result",
                value: stageResult,
                kind: .other,
                relativePathSegments: [
                    ".xcircuite",
                    "runs",
                    importSourceRunID,
                    "stages",
                    operationKey.operationID,
                    "result.json",
                ]
            )
            let retained = try XcircuiteRetainedImportStageResult(
                sourceRunID: importSourceRunID,
                result: stageResult,
                artifact: resultArtifact
            )
            retainedImportStageResult = retained
            retainedImportStageResultArtifact = resultArtifact
            retainedImportStageEvidenceArtifact = try artifacts.store(
                logicalID: "candidate-import-stage-evidence",
                value: retained,
                kind: .evidence
            )
        } else {
            importedStageArtifact = nil
            retainedImportStageResult = nil
            retainedImportStageEvidenceArtifact = nil
            retainedImportStageResultArtifact = nil
        }
        let sourceEvidenceDigest = if let retainedImportStageResult,
            stageThenImportStageID != nil {
            try XcircuiteStageImportEvidenceDigest.digest(
                for: retainedImportStageResult.result
            )
        } else {
            sourceArtifact.reference.digest
        }
        let mutationPlan = DesignMutationPlan(
            databaseID: databaseID,
            baseRevision: baseRevision,
            designSchemaBundleDigest: designSchemaBundleDigest,
            dependencyRootDigest: dependencyRootDigest,
            semanticDependencyGraphDigest: semanticGraphDigest,
            sourceEvidenceDigest: sourceEvidenceDigest,
            budget: try DesignMutationPlanBudget(
                maximumSegmentCount: 1,
                maximumPayloadByteCount: 1,
                maximumPreparedWriteCount: 1,
                maximumValidationReadCount: 1
            ),
            segments: [],
            planDigest: mutationPlanDigest
        )
        let mutationPlanArtifact = try artifacts.store(
            logicalID: "mutation-plan",
            value: mutationPlan
        )
        let commitReceipt = DesignCommitReceipt(
            operation: operation,
            requestDigest: requestDigest,
            planDigest: mutationPlanDigest,
            baseRevision: baseRevision,
            candidateRevision: candidateRevision,
            stateDigest: try Self.digest(7),
            changeSetDigest: try Self.digest(8),
            designSchemaBundleDigest: mutationPlan.designSchemaBundleDigest,
            dependencyRootDigest: dependencyRootDigest,
            semanticDependencyGraphDigest: semanticGraphDigest,
            facetRoots: [],
            outcomeDigest: try Self.digest(9)
        )
        let commitExecution = XcircuiteCandidateCommitExecution(
            runID: runID,
            candidatePlanID: candidatePlan.planID,
            operationKey: operationKey,
            handlerVersion: candidatePlan.handlerVersion,
            editScope: scope,
            mutationPlanDigest: mutationPlanDigest,
            requestDigest: requestDigest,
            commitResult: .committed(commitReceipt),
            verificationRequirements: verificationRequirements,
            reconciliationCheckCount: 0
        )
        let commitExecutionArtifact = try artifacts.store(
            logicalID: "commit-execution",
            value: commitExecution
        )
        let revisionDiff = DesignRevisionDiff(
            fromRevision: baseRevision,
            toRevision: mismatchRevisionDiff
                ? DesignRevisionReference(
                    databaseID: databaseID,
                    revisionID: DesignRevisionID(high: 91, low: 99)
                )
                : candidateRevision,
            stateChanged: true,
            schemaChanged: false,
            dependencyRootChanged: false,
            semanticDependencyGraphChanged: false,
            facetChanges: [],
            resourceReport: DesignRevisionDiffResourceReport(
                facetComparisonCount: 0,
                maximumFacetComparisonCount: 1
            )
        )
        let revisionDiffArtifact = try artifacts.store(
            logicalID: "candidate-design-revision-diff",
            value: revisionDiff,
            kind: .designDiff
        )
        var stageResultArtifacts: [FlowArtifactBinding] = []
        var rawEvidenceArtifacts: [FlowArtifactBinding] = []
        var stageEvidence: [FlowCandidateStageEvidence] = []
        for stageID in orderedStageIDs {
            let logicalPrefix = stageID.replacingOccurrences(of: ".", with: "-")
            let resultArtifact = try artifacts.store(
                logicalID: "\(logicalPrefix)-stage-result",
                data: Data(#"{"status":"passed"}"#.utf8)
            )
            let rawArtifact = try artifacts.store(
                logicalID: "\(logicalPrefix)-raw-evidence",
                data: Data(#"{"diagnostics":[]}"#.utf8)
            )
            stageResultArtifacts.append(resultArtifact)
            rawEvidenceArtifacts.append(rawArtifact)
            stageEvidence.append(FlowCandidateStageEvidence(
                stageID: stageID,
                candidateRevision: candidateRevision,
                semanticGraphDigest: semanticGraphDigest,
                result: resultArtifact.reference,
                rawEvidence: [rawArtifact.reference],
                status: .succeeded
            ))
        }
        let evidenceBinding = try FlowCandidateEvidenceBinding.contentAddressed(
            runID: runID,
            baseRevision: baseRevision,
            candidateRevision: candidateRevision,
            semanticGraphDigest: semanticGraphDigest,
            resolutionEvidenceDigest: resolutionEvidenceDigest,
            mutationPlanDigest: mutationPlanDigest,
            commitReceipt: commitExecutionArtifact.reference,
            stageEvidence: stageEvidence
        )
        let evidenceArtifact = try artifacts.store(
            logicalID: "verification-evidence",
            value: evidenceBinding
        )
        let decisionDate = Date(timeIntervalSince1970: 1_000)
        let reviewedEvidenceArtifact = mismatchApprovalEvidence
            ? stageResultArtifacts[0]
            : evidenceArtifact
        let approvalRecord = FlowApprovalRecord(
            runID: runID,
            stageID: "candidate-promotion-review",
            verdict: .approved,
            reviewer: "lineage-reviewer",
            reviewerKind: .human,
            createdAt: Date(timeIntervalSince1970: 900),
            evidence: FlowApprovalEvidenceBinding(
                plan: commitExecutionArtifact,
                stageResult: reviewedEvidenceArtifact,
                designDiff: mismatchApprovalDesignDiff
                    ? stageResultArtifacts[0]
                    : revisionDiffArtifact
            )
        )
        let approvalArtifact = try artifacts.store(
            logicalID: "human-approval",
            value: approvalRecord
        )
        let qualificationRecordArtifact: FlowArtifactBinding
        let qualificationEvidenceArtifacts: [FlowArtifactBinding]
        if invalidQualificationRecord {
            qualificationRecordArtifact = try artifacts.store(
                logicalID: "tool-qualification-record",
                data: Data(#"{"trust":"qualified"}"#.utf8)
            )
            qualificationEvidenceArtifacts = []
        } else {
            let qualification = try await Self.makeQualificationFixture(
                stageIDs: orderedStageIDs
                    + [stageThenImportStageID].compactMap { $0 }
            )
            qualificationRecordArtifact = try artifacts.importArtifact(
                qualification.recordArtifact.binding,
                data: qualification.recordArtifact.data
            )
            qualificationEvidenceArtifacts = try qualification.supportingArtifacts.map {
                try artifacts.importArtifact($0.binding, data: $0.data)
            }
        }
        let decision = try FlowCandidatePromotionDecision.contentAddressed(
            decisionID: "lineage-promotion-decision",
            runID: runID,
            candidateRevision: candidateRevision,
            semanticGraphDigest: semanticGraphDigest,
            evidenceBindingDigest: evidenceBinding.bindingDigest,
            designDiff: revisionDiffArtifact.reference,
            verdict: .authorized,
            reasonCodes: ["evidence-complete"],
            approvals: [approvalArtifact.reference],
            policyID: "lineage-policy",
            policyVersion: "1",
            decidedAt: decisionDate
        )
        let decisionArtifact = try artifacts.store(
            logicalID: "promotion-decision",
            value: decision
        )
        let authorization = try FlowCandidatePromotionAuthorization.contentAddressed(
            authorizationID: "lineage-promotion-authorization",
            decisionID: decision.decisionID,
            decisionDigest: decision.decisionDigest,
            databaseID: databaseID,
            targetReferenceName: "main",
            expectedGeneration: 4,
            expectedRevision: baseRevision,
            desiredRevision: candidateRevision,
            semanticGraphDigest: semanticGraphDigest,
            evidenceBindingDigest: evidenceBinding.bindingDigest,
            issuedAt: decisionDate,
            expiresAt: Date(timeIntervalSince1970: 2_000)
        )
        let authorizationArtifact = try artifacts.store(
            logicalID: "promotion-authorization",
            value: authorization
        )
        let promotionOperation = DesignDatabaseOperationReference(
            databaseID: databaseID,
            authorizationSubjectScopeID: operation.authorizationSubjectScopeID,
            operationID: try DesignDatabaseOperationID(
                rawValue: "lineage-reference-promotion"
            )
        )
        let promotionRequestDigest = try DesignReferenceUpdateDigest.request(
            operationID: promotionOperation.operationID,
            name: .main,
            expectedGeneration: authorization.expectedGeneration,
            expectedRevision: baseRevision,
            desiredRevision: candidateRevision,
            using: SHA256ContentDigester()
        )
        let promotionReceipt = DesignReferenceUpdateReceipt(
            operation: promotionOperation,
            name: .main,
            previousRevision: baseRevision,
            currentRevision: candidateRevision,
            generation: 5,
            outcomeDigest: try DesignReferenceUpdateDigest.appliedOutcome(
                operation: promotionOperation,
                requestDigest: promotionRequestDigest,
                name: .main,
                previousRevision: baseRevision,
                currentRevision: candidateRevision,
                generation: 5,
                using: SHA256ContentDigester()
            )
        )
        let promotionRecord = XcircuiteCandidatePromotionRecord(
            runID: runID,
            authorization: authorization,
            operation: promotionOperation,
            requestDigest: promotionRequestDigest,
            initialResult: .applied(promotionReceipt),
            status: .applied(promotionReceipt),
            reconciliationCheckCount: 0,
            recordedAt: Date(timeIntervalSince1970: 1_100)
        )
        let promotionRecordArtifact = try artifacts.store(
            logicalID: "promotion-record",
            value: promotionRecord
        )
        let signoffArtifact = try artifacts.store(
            logicalID: "signoff-bundle",
            data: Data(#"{"status":"release-ready"}"#.utf8),
            kind: .release
        )
        let releaseReviewedArtifact = try artifacts.store(
            logicalID: "release-reviewed-stage-result",
            value: FlowStageResult(
                stageID: "release-signoff-review",
                status: .succeeded,
                artifacts: [signoffArtifact]
            )
        )
        let releaseApprovalRecord = FlowApprovalRecord(
            runID: runID,
            stageID: "release-signoff-review",
            verdict: .approved,
            reviewer: "lineage-release-reviewer",
            reviewerKind: .human,
            createdAt: Date(timeIntervalSince1970: 1_200),
            evidence: FlowApprovalEvidenceBinding(
                plan: commitExecutionArtifact,
                stageResult: releaseReviewedArtifact,
                designDiff: revisionDiffArtifact
            )
        )
        let releaseApprovalArtifact = try artifacts.store(
            logicalID: "release-approval",
            value: releaseApprovalRecord
        )
        let retentionOperation = DesignDatabaseOperationReference(
            databaseID: databaseID,
            authorizationSubjectScopeID: operation.authorizationSubjectScopeID,
            operationID: try DesignDatabaseOperationID(
                rawValue: "lineage-release-retention"
            )
        )
        let dependencyResolutionReferences = omitDependencyResolutionFromRelease
            ? []
            : [
                dependencyGraphArtifact.reference,
                dependencyResolutionEvidenceArtifact.reference,
            ]
        let dependencyLineageReferences = dependencyContentArtifacts.map(\.reference)
            + allDependencyVerificationArtifacts.map(\.reference)
        let importStageReferences = omitImportStageFromRelease
            ? []
            : [retainedImportStageEvidenceArtifact?.reference]
                .compactMap { $0 }
                + [retainedImportStageResultArtifact?.reference]
                .compactMap { $0 }
                + [importedStageArtifact?.reference].compactMap { $0 }
        let retainedReferences = dependencyResolutionReferences + [
            commitExecutionArtifact.reference,
            revisionDiffArtifact.reference,
            approvalArtifact.reference,
            releaseApprovalArtifact.reference,
            signoffArtifact.reference,
            releaseReviewedArtifact.reference,
            qualificationRecordArtifact.reference,
        ] + stageResultArtifacts.map(\.reference)
            + rawEvidenceArtifacts.map(\.reference)
            + dependencyLineageReferences
            + qualificationEvidenceArtifacts.map(\.reference)
            + importStageReferences
        let releaseBundle = ReleaseExactBundle(
            rootRevision: candidateRevision,
            databaseRevisions: [
                ReleaseDatabaseRevisionBinding(
                    databaseRole: "design",
                    revision: candidateRevision
                ),
            ],
            semanticDependencyGraphDigest: semanticGraphDigest,
            contentIdentities: Array(Set(retainedReferences.map(\.id))),
            approvalContentIdentities: [releaseApprovalArtifact.reference.id],
            qualificationContentIdentities: [qualificationRecordArtifact.reference.id],
            retentionReceipts: [
                DesignRevisionRetentionReceipt(
                    operation: retentionOperation,
                    claimID: try DesignRevisionRetentionID(
                        rawValue: "lineage-release"
                    ),
                    revision: candidateRevision,
                    generation: 1,
                    reachabilityGeneration: 1,
                    state: .active,
                    outcomeDigest: try Self.digest(15)
                ),
            ]
        )
        let releaseBundleArtifact = try artifacts.store(
            logicalID: "release-bundle",
            value: releaseBundle
        )
        let artifactInventory = XcircuiteAgentLoopLineage.Artifacts(
            source: sourceArtifact,
            dependencyGraph: dependencyGraphArtifact,
            dependencyResolutionEvidence: dependencyResolutionEvidenceArtifact,
            dependencyContentArtifacts: omitDependencyContentArtifact
                ? []
                : dependencyContentArtifacts,
            dependencyVerificationArtifacts: omitDependencyVerificationArtifact
                ? []
                : allDependencyVerificationArtifacts,
            planningProblem: planningProblemArtifact,
            candidatePlan: candidatePlanArtifact,
            mutationPlan: mutationPlanArtifact,
            commitExecution: commitExecutionArtifact,
            revisionDiff: revisionDiffArtifact,
            importStageEvidence: omitImportStageResult
                ? nil
                : retainedImportStageEvidenceArtifact,
            importStageResult: omitImportStageResult
                ? nil
                : retainedImportStageResultArtifact,
            importStageArtifacts: omitImportStageResult
                ? []
                : [importedStageArtifact].compactMap { $0 },
            verificationEvidence: evidenceArtifact,
            promotionDecision: decisionArtifact,
            promotionAuthorization: authorizationArtifact,
            approvalArtifacts: [approvalArtifact],
            releaseApprovalArtifacts: [releaseApprovalArtifact],
            verificationArtifacts: Self.uniqueBindingsByReference(
                omitRawEvidenceBinding
                    ? stageResultArtifacts
                    : stageResultArtifacts + rawEvidenceArtifacts
            ),
            qualificationRecords: [qualificationRecordArtifact],
            qualificationEvidenceArtifacts: qualificationEvidenceArtifacts,
            promotionRecord: promotionRecordArtifact,
            releaseBundle: releaseBundleArtifact
        )
        let lineage = XcircuiteAgentLoopLineage(
            lineageID: "\(runID)-lineage",
            runID: runID,
            dependencyGraph: dependencyGraph,
            dependencyResolutionEvidence: dependencyResolutionEvidence,
            planningProblem: planningProblem,
            candidatePlan: candidatePlan,
            operationRegistration: operationRegistration,
            mutationPlan: mutationPlan,
            commitExecution: commitExecution,
            revisionDiff: revisionDiff,
            importStageResult: omitImportStageResult
                ? nil
                : retainedImportStageResult,
            verificationEvidence: evidenceBinding,
            promotionDecision: decision,
            promotionAuthorization: authorization,
            promotionRecord: promotionRecord,
            releaseBundle: releaseBundle,
            artifacts: artifactInventory
        )
        let lineageArtifact = try artifacts.store(
            logicalID: "agent-loop-lineage",
            value: lineage
        )
        if tamperSourceArtifact {
            try artifacts.tamperContent(for: sourceArtifact)
        }
        if tamperImportStageResult,
           let retainedImportStageResultArtifact {
            try artifacts.tamperContent(for: retainedImportStageResultArtifact)
        }
        let importSourceManifests: [String: FlowRunManifest]
        if let retainedImportStageResult, !omitImportSourceManifest {
            importSourceManifests = [
                retainedImportStageResult.sourceRunID: try FlowRunManifest(
                    runID: retainedImportStageResult.sourceRunID,
                    status: .succeeded,
                    actor: FlowRunActor(
                        kind: .system,
                        identifier: "lineage-test"
                    ),
                    createdAt: Date(timeIntervalSince1970: 100),
                    updatedAt: Date(timeIntervalSince1970: 102),
                    startedAt: Date(timeIntervalSince1970: 100),
                    finishedAt: Date(timeIntervalSince1970: 102),
                    artifacts: [retainedImportStageResult.artifact]
                        + retainedImportStageResult.result.artifacts
                ),
            ]
        } else {
            importSourceManifests = [:]
        }

        self.operationRegistry = registry
        self.lineage = lineage
        self.lineageArtifact = lineageArtifact
        self.artifactContents = artifacts.contents
        self.auditor = XcircuiteAgentLoopLineageAuditor(
            operationRegistry: registry,
            reader: InMemoryLineageArtifactReader(
                contents: artifacts.contents,
                manifests: importSourceManifests
            )
        )
    }

    private static func makeQualificationFixture(
        stageIDs: [String]
    ) async throws -> RetainedQualificationFixture {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "AgentLoopQualification-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        do {
            try FileManager.default.createDirectory(
                at: root,
                withIntermediateDirectories: true
            )
            let descriptor = ToolDescriptor(
                toolID: "lineage-native-drc",
                displayName: "Lineage native DRC",
                kind: .drc,
                version: "1",
                capabilities: stageIDs.map { stageID in
                    ToolCapability(
                        operationID: stageID,
                        inputFormats: [.json],
                        outputFormats: [.json]
                    )
                },
                trustProfile: ToolTrustProfile(level: .unknown),
                environment: ToolEnvironment(platform: "test")
            )
            let record = try await QualifiedToolFixtures.qualificationRecord(
                for: descriptor,
                level: .corpusChecked,
                projectRoot: root
            )
            let store = try XcircuiteWorkspaceStore(projectRoot: root)
            let manifest = try await store.loadManifest()
            var artifacts: [RetainedQualificationArtifact] = []
            for binding in manifest.files {
                artifacts.append(RetainedQualificationArtifact(
                    binding: binding,
                    data: try await store.loadArtifactContent(for: binding)
                ))
            }
            guard let recordArtifact = artifacts.first(where: {
                $0.binding.logicalID == "lineage-native-drc-qualification-record"
            }) else {
                throw LineageFixtureError.qualificationRecordMissing
            }
            let canonicalRecordData = try record.canonicalData()
            guard recordArtifact.data == canonicalRecordData else {
                throw LineageFixtureError.qualificationRecordMismatch
            }
            let result = RetainedQualificationFixture(
                recordArtifact: recordArtifact,
                supportingArtifacts: artifacts.filter {
                    $0.binding != recordArtifact.binding
                }
            )
            try FileManager.default.removeItem(at: root)
            return result
        } catch let primaryError {
            if FileManager.default.fileExists(
                atPath: root.path(percentEncoded: false)
            ) {
                do {
                    try FileManager.default.removeItem(at: root)
                } catch let cleanupError {
                    throw LineageFixtureError.temporaryCleanupFailed(
                        primary: String(describing: primaryError),
                        cleanup: String(describing: cleanupError)
                    )
                }
            }
            throw primaryError
        }
    }

    private static func digest(_ value: UInt8) throws -> ContentDigest {
        let byte = String(format: "%02x", value)
        return try ContentDigest(
            algorithm: .sha256,
            hexadecimalValue: String(repeating: byte, count: 32)
        )
    }

    private static func uniqueBindingsByReference(
        _ bindings: [FlowArtifactBinding]
    ) -> [FlowArtifactBinding] {
        var seen = Set<ArtifactReference>()
        return bindings.filter { seen.insert($0.reference).inserted }
    }
}

private struct LineageArtifactBuilder {
    private let rootID: ArtifactRootID
    private(set) var contents: [FlowArtifactBinding: Data] = [:]

    init(rootID: ArtifactRootID? = nil) throws {
        self.rootID = try rootID ?? ArtifactRootID(
            rawValue: "lineage-test-root"
        )
    }

    mutating func store<Value: Encodable>(
        logicalID: String,
        value: Value,
        kind: ArtifactKind = .report,
        role: ArtifactRole = .output,
        relativePathSegments: [String]? = nil
    ) throws -> FlowArtifactBinding {
        try store(
            logicalID: logicalID,
            data: JSONEncoder().encode(value),
            kind: kind,
            role: role,
            relativePathSegments: relativePathSegments
        )
    }

    mutating func store(
        logicalID: String,
        data: Data,
        kind: ArtifactKind = .report,
        role: ArtifactRole = .output,
        relativePathSegments: [String]? = nil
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
                relativePath: ArtifactRelativePath(
                    segments: relativePathSegments ?? [
                        "lineage",
                        "\(logicalID).json",
                    ]
                )
            )
        )
        contents[binding] = data
        return binding
    }

    mutating func importArtifact(
        _ source: FlowArtifactBinding,
        data: Data
    ) throws -> FlowArtifactBinding {
        let digest = try SHA256ContentDigester().digest(data: data)
        guard UInt64(data.count) == source.reference.byteCount,
              digest == source.reference.digest else {
            throw LineageFixtureError.importedArtifactIdentityMismatch(
                source.logicalID
            )
        }
        let binding = try FlowArtifactBinding(
            logicalID: source.logicalID,
            reference: source.reference,
            availability: .local(
                artifactID: source.reference.id,
                rootID: rootID,
                relativePath: ArtifactRelativePath(segments: [
                    "lineage",
                    "qualification",
                    "\(source.logicalID).json",
                ])
            ),
            producer: source.producer
        )
        contents[binding] = data
        return binding
    }

    mutating func tamperContent(
        for binding: FlowArtifactBinding
    ) throws {
        guard var data = contents[binding], let firstIndex = data.indices.first else {
            throw InMemoryLineageArtifactReaderError.missing(binding.logicalID)
        }
        data[firstIndex] ^= 1
        contents[binding] = data
    }
}

private struct InMemoryLineageArtifactReader:
    XcircuiteAgentLoopLineageArtifactReading
{
    let contents: [FlowArtifactBinding: Data]
    let manifests: [String: FlowRunManifest]

    init(
        contents: [FlowArtifactBinding: Data],
        manifests: [String: FlowRunManifest] = [:]
    ) {
        self.contents = contents
        self.manifests = manifests
    }

    func loadArtifactContent(
        for binding: FlowArtifactBinding
    ) async throws -> Data {
        guard let data = contents[binding] else {
            throw InMemoryLineageArtifactReaderError.missing(binding.logicalID)
        }
        guard UInt64(data.count) == binding.reference.byteCount else {
            throw InMemoryLineageArtifactReaderError.byteCountMismatch(
                binding.logicalID
            )
        }
        return data
    }

    func loadRunManifest(runID: String) async throws -> FlowRunManifest {
        guard let manifest = manifests[runID] else {
            throw InMemoryLineageArtifactReaderError.missingRunManifest(runID)
        }
        return manifest
    }
}

private enum InMemoryLineageArtifactReaderError: Error, Sendable {
    case missing(String)
    case byteCountMismatch(String)
    case missingRunManifest(String)
}

private struct LineageMutationCompiler: XcircuiteMutationPlanCompiling {
    func compileMutationPlan(
        _ request: XcircuiteMutationPlanCompilationRequest,
        baseSnapshot: DesignReadSnapshotView
    ) async throws -> DesignMutationPlan {
        _ = request
        _ = baseSnapshot
        throw LineageFixtureError.unexpectedCompilerInvocation
    }
}

private struct LineageImportPlanner: XcircuiteDesignImportPlanning {
    func compileImportMutationPlan(
        stageResult: FlowStageResult,
        request: XcircuiteMutationPlanCompilationRequest,
        baseSnapshot: DesignReadSnapshotView
    ) async throws -> DesignMutationPlan {
        _ = stageResult
        _ = request
        _ = baseSnapshot
        throw LineageFixtureError.unexpectedCompilerInvocation
    }
}

private struct LineageActionProposer: XcircuiteCandidateActionProposalMaking {
    func proposeCandidateActions(
        for draft: XcircuitePlanningProblemDraft,
        operation: XcircuiteOperationRegistration
    ) async throws -> [XcircuitePlanningCandidateAction] {
        _ = draft
        _ = operation
        throw LineageFixtureError.unexpectedProposerInvocation
    }
}

private enum LineageFixtureError: Error, Sendable {
    case artifactRootMismatch(String)
    case verificationStageMissing
    case duplicateVerificationStage
    case unexpectedCompilerInvocation
    case unexpectedProposerInvocation
    case qualificationRecordMissing
    case qualificationRecordMismatch
    case importedArtifactIdentityMismatch(String)
    case temporaryCleanupFailed(primary: String, cleanup: String)
}

private struct RetainedQualificationArtifact: Sendable, Hashable {
    let binding: FlowArtifactBinding
    let data: Data
}

private struct RetainedQualificationFixture: Sendable {
    let recordArtifact: RetainedQualificationArtifact
    let supportingArtifacts: [RetainedQualificationArtifact]
}
