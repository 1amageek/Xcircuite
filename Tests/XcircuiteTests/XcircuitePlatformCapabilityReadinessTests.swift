import Foundation
import Testing
import Xcircuite
import XcircuiteFlowCLISupport

@Suite("Xcircuite platform capability readiness")
struct XcircuitePlatformCapabilityReadinessTests {
    @Test func assessorBuildsMilestoneReadinessFromActionDomains() async throws {
        let report = try XcircuitePlatformCapabilityReadinessAssessor().assess(
            runID: "capability-run",
            generatedAt: "2026-06-28T00:00:00Z"
        )

        #expect(report.schemaVersion == 5)
        #expect(report.reportID == "xcircuite-platform-capability-readiness")
        #expect(report.actionDomainRunID == "capability-run")
        #expect(report.summary.domainCount >= 5)
        #expect(report.summary.operationCount > 0)
        #expect(report.summary.testEvidenceCount == Self.expectedDefaultTestEvidenceIDs.count)
        #expect(Set(report.testEvidence.map(\.evidenceID)) == Self.expectedDefaultTestEvidenceIDs)
        #expect(report.summary.validTestEvidenceCount == 0)
        #expect(report.summary.invalidTestEvidenceCount == report.summary.testEvidenceCount)
        #expect(report.summary.unverifiedTestEvidenceCount == report.summary.testEvidenceCount)
        #expect(report.summary.passedTestEvidenceCount == 0)
        #expect(report.summary.failedTestEvidenceCount == 0)
        #expect(report.summary.testEvidenceDiagnosticCount == Self.expectedDefaultUnverifiedDiagnosticCount)
        #expect(report.summary.milestoneCount == 5)
        #expect(report.status == .failed)
        #expect(report.summary.failedCount == 5)
        #expect(report.summary.passedCount == 0)
        #expect(report.summary.partialCount == 0)
        #expect(report.milestones.map(\.milestoneID) == [
            "standalone-local-signoff",
            "agent-operable-design-loop",
            "human-review-audit",
            "standard-format-grounding",
            "post-layout-improvement-loop",
        ])

        let standalone = try #require(report.milestones.first { $0.milestoneID == "standalone-local-signoff" })
        #expect(standalone.status == .failed)
        #expect(standalone.requiredDomains.missing.isEmpty)
        #expect(standalone.requiredOperations.missing.isEmpty)
        #expect(standalone.requiredArtifacts.missing.isEmpty)
        #expect(standalone.requiredVerificationGates.missing.isEmpty)
        #expect(!standalone.requiredTestEvidence.missing.isEmpty)
        #expect(standalone.requiredOperations.present.contains("simulation.run-analysis"))
        #expect(standalone.requiredArtifacts.present.contains("simulation-summary"))
        #expect(standalone.requiredVerificationGates.present.contains("simulation-summary"))
        #expect(standalone.diagnostics.contains {
            $0.code == "test-evidence-execution-unverified"
                && $0.nextActions.contains("run-test-evidence:xci-runtime-local-signoff-flow")
        })

        let agentLoop = try #require(report.milestones.first { $0.milestoneID == "agent-operable-design-loop" })
        #expect(agentLoop.status == .failed)
        #expect(agentLoop.requiredOperations.present.contains("simulation.export-metric-report"))
        #expect(agentLoop.requiredArtifacts.present.contains("simulation-metric-report"))
        #expect(report.summary.verifiedAgentLoopLineageCount == 0)
        #expect(report.agentLoopLineages.isEmpty)
        #expect(agentLoop.diagnostics.contains {
            $0.code == "agent-loop-lineage-missing"
                && $0.nextActions.contains("audit-agent-loop-lineage")
        })

        let humanReview = try #require(report.milestones.first { $0.milestoneID == "human-review-audit" })
        #expect(humanReview.status == .failed)
        #expect(humanReview.requiredOperations.missing.isEmpty)
        #expect(humanReview.requiredArtifacts.missing.isEmpty)
        #expect(humanReview.requiredVerificationGates.missing.isEmpty)
        #expect(humanReview.plannedOperations == humanReview.requiredOperations.present.sorted())
        #expect(humanReview.nextActions.contains("implement-operation:lvs.waiver-review"))

        let standardFormats = try #require(report.milestones.first { $0.milestoneID == "standard-format-grounding" })
        #expect(standardFormats.status == .failed)
        #expect(standardFormats.requiredOperations.present.contains("simulation.import-spice"))
        #expect(standardFormats.requiredArtifacts.present.contains("simulation-netlist"))
        #expect(standardFormats.requiredOperations.present.contains("drc.import-foundry-rule-seed"))
        #expect(standardFormats.requiredArtifacts.present.contains("drc-foundry-rule-import-report"))
        #expect(standardFormats.requiredTestEvidence.present.isEmpty)
        #expect(standardFormats.partialOperations.isEmpty)
        #expect(!standardFormats.nextActions.contains("complete-operation:drc.import-foundry-rule-seed"))
        #expect(standardFormats.nextActions.contains("run-test-evidence:drc-foundry-rule-import-agent-envelope"))

        let postLayout = try #require(report.milestones.first { $0.milestoneID == "post-layout-improvement-loop" })
        #expect(postLayout.status == .failed)
        #expect(postLayout.requiredOperations.missing.isEmpty)
        #expect(postLayout.requiredArtifacts.missing.isEmpty)
        #expect(postLayout.requiredVerificationGates.missing.isEmpty)
        #expect(postLayout.requiredOperations.present.contains("simulation.compare-post-layout"))
        #expect(postLayout.requiredArtifacts.present.contains("post-layout-comparison"))
        #expect(postLayout.plannedOperations == postLayout.requiredOperations.present.sorted())
        #expect(postLayout.nextActions.contains("implement-operation:pex.metric-recovery-objective"))

        let data = try JSONEncoder().encode(report)
        let decoded = try JSONDecoder().decode(XcircuitePlatformCapabilityReadinessReport.self, from: data)
        #expect(decoded == report)
    }

    @Test func assessorRejectsSelfReportedPassingTestEvidence() async throws {
        let baseline = try XcircuitePlatformCapabilityReadinessAssessor().assess(
            runID: "capability-run",
            generatedAt: "2026-06-28T00:00:00Z"
        )
        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "verified-capability-run",
            generatedAt: "2026-06-28T00:00:00Z"
        )

        let report = XcircuitePlatformCapabilityReadinessAssessor().assess(
            actionDomainSnapshot: snapshot,
            testEvidence: syntheticallyPassedExecutionEvidence(from: baseline)
        )

        #expect(report.status == .failed)
        #expect(report.summary.passedTestEvidenceCount == 0)
        #expect(report.summary.invalidTestEvidenceCount == report.summary.testEvidenceCount)
        #expect(report.diagnostics.contains { $0.code == "test-evidence-root-missing" })
    }

    @Test func defaultTestEvidenceUsesExecutableXcodeIdentifiersAndBoundedTimeouts() throws {
        let report = try XcircuitePlatformCapabilityReadinessAssessor().assess(
            runID: "default-evidence-command-contract",
            generatedAt: "2026-06-28T00:00:00Z"
        )

        #expect(report.testEvidence.count == Self.expectedDefaultTestEvidence.count)
        for evidence in report.testEvidence {
            let expected = try #require(Self.expectedDefaultTestEvidence[evidence.evidenceID])
            #expect(evidence.testFilter == expected.testFilter)
            #expect(evidence.command.prefix(4).elementsEqual([
                "perl", "-e", "alarm shift; exec @ARGV", "120",
            ]))
            #expect(evidence.command.contains("/usr/bin/xcodebuild"))
            #expect(evidence.command.contains("test"))
            #expect(evidence.command.contains("-scheme"))
            #expect(evidence.command.contains(expected.scheme))
            #expect(evidence.command.contains("-only-testing:\(expected.onlyTesting)"))
        }
    }

    @Test func platformCapabilityCLIEmitsDecodableReadinessReport() async throws {
        let json = try await XcircuiteFlowCLICommand.run(arguments: [
            "inspect-platform-capabilities",
            "--run-id",
            "cli-capabilities",
            "--generated-at",
            "2026-06-28T01:02:03Z",
        ])
        let report = try JSONDecoder().decode(
            XcircuitePlatformCapabilityReadinessReport.self,
            from: Data(json.utf8)
        )

        #expect(report.actionDomainRunID == "cli-capabilities")
        #expect(report.actionDomainGeneratedAt == "2026-06-28T01:02:03Z")
        #expect(report.summary.milestoneCount == 5)
        #expect(report.status == .failed)
        #expect(report.summary.failedCount == 5)
        #expect(report.summary.passedCount == 0)
        #expect(report.summary.partialCount == 0)
        #expect(report.summary.testEvidenceCount == Self.expectedDefaultTestEvidenceIDs.count)
        #expect(Set(report.testEvidence.map(\.evidenceID)) == Self.expectedDefaultTestEvidenceIDs)
        #expect(report.summary.validTestEvidenceCount == 0)
        #expect(report.summary.invalidTestEvidenceCount == report.summary.testEvidenceCount)
        #expect(report.summary.unverifiedTestEvidenceCount == report.summary.testEvidenceCount)
        #expect(report.summary.passedTestEvidenceCount == 0)
        #expect(report.summary.failedTestEvidenceCount == 0)
        #expect(report.summary.testEvidenceDiagnosticCount == Self.expectedDefaultUnverifiedDiagnosticCount)
        #expect(json.contains(#""validTestEvidenceCount""#))
        #expect(json.contains(#""invalidTestEvidenceCount""#))
        #expect(!json.contains(#""executionStatus""#))
        #expect(report.testEvidence.contains {
            $0.evidenceID == "drc-foundry-rule-import-agent-envelope"
                && $0.packagePath == "DRCEngine"
                && $0.testFilter == "DRCCLIOptionsTests/foundryRuleImportCLIEmitsDecodableAgentEnvelope()"
        })
        #expect(report.nextActions.contains("run-test-evidence:drc-foundry-rule-import-agent-envelope"))
        #expect(report.milestones.allSatisfy { !$0.requiredOperations.required.isEmpty })
        #expect(report.milestones.allSatisfy { !$0.requiredTestEvidence.required.isEmpty })
    }

    @Test func platformCapabilityCLIRejectsSelfReportedVerifiedTestEvidenceReport() async throws {
        let baselineJSON = try await XcircuiteFlowCLICommand.run(arguments: [
            "inspect-platform-capabilities",
            "--run-id",
            "cli-capabilities-baseline",
            "--generated-at",
            "2026-06-28T01:02:03Z",
        ])
        var baseline = try JSONDecoder().decode(
            XcircuitePlatformCapabilityReadinessReport.self,
            from: Data(baselineJSON.utf8)
        )
        baseline.testEvidence = syntheticallyPassedExecutionEvidence(from: baseline)
        let evidenceURL = FileManager.default.temporaryDirectory
            .appending(path: "platform-capability-verified-evidence-\(UUID().uuidString).json")
        let evidenceData = try JSONEncoder().encode(baseline)
        try evidenceData.write(to: evidenceURL, options: [.atomic])
        defer {
            removeTemporaryEvidence(at: evidenceURL)
        }

        let json = try await XcircuiteFlowCLICommand.run(arguments: [
            "inspect-platform-capabilities",
            "--run-id",
            "cli-capabilities-verified",
            "--generated-at",
            "2026-06-28T01:02:03Z",
            "--test-evidence",
            evidenceURL.path(percentEncoded: false),
        ])
        let report = try JSONDecoder().decode(
            XcircuitePlatformCapabilityReadinessReport.self,
            from: Data(json.utf8)
        )

        #expect(report.status == .failed)
        #expect(report.summary.passedTestEvidenceCount == 0)
        #expect(report.summary.invalidTestEvidenceCount == report.summary.testEvidenceCount)
    }

    @Test func assessorKeepsMilestonePartialWhenRequiredOperationIsPartial() async throws {
        let snapshot = try snapshotWithOperation(
            "drc.import-foundry-rule-seed",
            maturity: "partial"
        )

        let report = try XcircuitePlatformCapabilityReadinessAssessor().assess(
            actionDomainSnapshot: snapshot,
            testEvidence: unverifiedDefaultTestEvidence()
        )
        let standardFormats = try #require(report.milestones.first {
            $0.milestoneID == "standard-format-grounding"
        })

        #expect(report.status == .failed)
        #expect(report.summary.passedCount == 0)
        #expect(report.summary.partialCount == 0)
        #expect(report.summary.failedCount == 5)
        #expect(standardFormats.status == .failed)
        #expect(standardFormats.requiredOperations.missing.isEmpty)
        #expect(standardFormats.requiredArtifacts.missing.isEmpty)
        #expect(standardFormats.requiredVerificationGates.missing.isEmpty)
        #expect(standardFormats.partialOperations == ["drc.import-foundry-rule-seed"])
        #expect(standardFormats.diagnostics.contains {
            $0.severity == "warning"
                && $0.code == "required-operation-partial"
                && $0.nextActions.contains("complete-operation:drc.import-foundry-rule-seed")
                && $0.nextActions.contains("validate-operation:drc.import-foundry-rule-seed")
        })
        #expect(report.nextActions.contains("complete-operation:drc.import-foundry-rule-seed"))
        #expect(report.nextActions.contains("validate-operation:drc.import-foundry-rule-seed"))
    }

    @Test func assessorReportsPlannedRecoverySeparatelyFromPartialECO() async throws {
        let snapshot = try snapshotWithOperation(
            "physical.eco",
            maturity: "partial"
        )

        let report = try XcircuitePlatformCapabilityReadinessAssessor().assess(
            actionDomainSnapshot: snapshot,
            testEvidence: unverifiedDefaultTestEvidence()
        )
        let postLayout = try #require(report.milestones.first {
            $0.milestoneID == "post-layout-improvement-loop"
        })

        #expect(report.status == .failed)
        #expect(report.summary.passedCount == 0)
        #expect(report.summary.partialCount == 0)
        #expect(report.summary.failedCount == 5)
        #expect(postLayout.status == .failed)
        #expect(postLayout.requiredOperations.missing.isEmpty)
        #expect(postLayout.requiredArtifacts.missing.isEmpty)
        #expect(postLayout.requiredVerificationGates.missing.isEmpty)
        #expect(postLayout.partialOperations == ["physical.eco"])
        #expect(postLayout.plannedOperations == [
            "electrical-signoff", "layout-command-replay", "pex.metric-recovery-objective",
            "simulation.compare-post-layout", "timing.signal-integrity", "timing.sta",
        ])
        #expect(postLayout.diagnostics.contains {
            $0.severity == "warning"
                && $0.code == "required-operation-planned"
                && $0.nextActions.contains("implement-operation:pex.metric-recovery-objective")
                && $0.nextActions.contains("add-regression-test:pex.metric-recovery-objective")
        })
        #expect(report.nextActions.contains("implement-operation:pex.metric-recovery-objective"))
        #expect(report.nextActions.contains("add-regression-test:pex.metric-recovery-objective"))
    }

    @Test func assessorFailsMilestoneWhenRequiredTestEvidenceIsMissing() async throws {
        let assessor = XcircuitePlatformCapabilityReadinessAssessor()
        let baseline = try assessor.assess(
            runID: "test-evidence-baseline",
            generatedAt: "2026-06-28T00:00:00Z"
        )
        let reducedEvidence = baseline.testEvidence.filter {
            $0.evidenceID != "drc-foundry-rule-import-agent-envelope"
        }
        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "test-evidence-gap",
            generatedAt: "2026-06-28T00:00:00Z"
        )

        let report = assessor.assess(
            actionDomainSnapshot: snapshot,
            testEvidence: reducedEvidence
        )
        let standardFormats = try #require(report.milestones.first {
            $0.milestoneID == "standard-format-grounding"
        })

        #expect(report.status == .failed)
        #expect(report.summary.passedCount == 0)
        #expect(report.summary.partialCount == 0)
        #expect(report.summary.failedCount == 5)
        #expect(standardFormats.status == .failed)
        #expect(standardFormats.requiredOperations.missing.isEmpty)
        #expect(standardFormats.requiredArtifacts.missing.isEmpty)
        #expect(standardFormats.requiredVerificationGates.missing.isEmpty)
        #expect(standardFormats.requiredTestEvidence.missing.contains(
            "drc-foundry-rule-import-agent-envelope"
        ))
        #expect(report.diagnostics.contains {
            $0.severity == "error"
                && $0.code == "required-test-evidence-missing"
                && $0.milestoneID == "standard-format-grounding"
                && $0.nextActions.contains("add-test-evidence:drc-foundry-rule-import-agent-envelope")
                && $0.nextActions.contains("add-regression-test:drc-foundry-rule-import-agent-envelope")
        })
        #expect(report.nextActions.contains("add-test-evidence:drc-foundry-rule-import-agent-envelope"))
        #expect(report.nextActions.contains("add-regression-test:drc-foundry-rule-import-agent-envelope"))
    }

    @Test func assessorFailsMilestoneWhenRequiredTestEvidenceDoesNotCoverMilestone() async throws {
        let assessor = XcircuitePlatformCapabilityReadinessAssessor()
        let baseline = try assessor.assess(
            runID: "test-evidence-baseline",
            generatedAt: "2026-06-28T00:00:00Z"
        )
        var mismatchedEvidence = baseline.testEvidence
        let evidenceIndex = try #require(mismatchedEvidence.firstIndex {
            $0.evidenceID == "drc-foundry-rule-import-agent-envelope"
        })
        mismatchedEvidence[evidenceIndex].coveredMilestoneIDs = ["agent-operable-design-loop"]
        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "test-evidence-mismatch",
            generatedAt: "2026-06-28T00:00:00Z"
        )

        let report = assessor.assess(
            actionDomainSnapshot: snapshot,
            testEvidence: mismatchedEvidence
        )
        let standardFormats = try #require(report.milestones.first {
            $0.milestoneID == "standard-format-grounding"
        })

        #expect(report.status == .failed)
        #expect(report.summary.invalidTestEvidenceCount == report.summary.testEvidenceCount)
        #expect(standardFormats.status == .failed)
        #expect(standardFormats.requiredTestEvidence.missing.contains(
            "drc-foundry-rule-import-agent-envelope"
        ))
        #expect(report.diagnostics.contains {
            $0.code == "required-test-evidence-missing"
                && $0.milestoneID == "standard-format-grounding"
        })
    }

    @Test func assessorFailsMilestoneWhenRequiredTestEvidenceExecutionFailed() async throws {
        let assessor = XcircuitePlatformCapabilityReadinessAssessor()
        let baseline = try assessor.assess(
            runID: "test-evidence-baseline",
            generatedAt: "2026-06-28T00:00:00Z"
        )
        var failedEvidence = baseline.testEvidence
        let evidenceIndex = try #require(failedEvidence.firstIndex {
            $0.evidenceID == "drc-foundry-rule-import-agent-envelope"
        })
        failedEvidence[evidenceIndex].exitStatus = 1
        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "test-evidence-failed",
            generatedAt: "2026-06-28T00:00:00Z"
        )

        let report = assessor.assess(
            actionDomainSnapshot: snapshot,
            testEvidence: failedEvidence
        )
        let standardFormats = try #require(report.milestones.first {
            $0.milestoneID == "standard-format-grounding"
        })

        #expect(report.status == .failed)
        #expect(report.summary.failedTestEvidenceCount == 1)
        #expect(report.summary.invalidTestEvidenceCount == report.summary.testEvidenceCount)
        #expect(standardFormats.status == .failed)
        #expect(standardFormats.requiredTestEvidence.missing.contains(
            "drc-foundry-rule-import-agent-envelope"
        ))
        #expect(standardFormats.diagnostics.contains {
            $0.severity == "error"
                && $0.code == "test-evidence-execution-failed"
                && $0.nextActions.contains("rerun-test-evidence:drc-foundry-rule-import-agent-envelope")
                && $0.nextActions.contains("fix-regression:drc-foundry-rule-import-agent-envelope")
        })
    }

    @Test func assessorRejectsRequiredTestEvidenceWithoutExecutableCommand() async throws {
        let assessor = XcircuitePlatformCapabilityReadinessAssessor()
        let baseline = try assessor.assess(
            runID: "test-evidence-baseline",
            generatedAt: "2026-06-28T00:00:00Z"
        )
        var invalidEvidence = baseline.testEvidence
        let evidenceIndex = try #require(invalidEvidence.firstIndex {
            $0.evidenceID == "drc-foundry-rule-import-agent-envelope"
        })
        invalidEvidence[evidenceIndex].invocation.scheme = ""
        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "test-evidence-command-gap",
            generatedAt: "2026-06-28T00:00:00Z"
        )

        let report = assessor.assess(
            actionDomainSnapshot: snapshot,
            testEvidence: invalidEvidence
        )
        let standardFormats = try #require(report.milestones.first {
            $0.milestoneID == "standard-format-grounding"
        })

        #expect(report.status == .failed)
        #expect(report.summary.invalidTestEvidenceCount == report.summary.testEvidenceCount)
        #expect(report.summary.testEvidenceDiagnosticCount > 1)
        #expect(standardFormats.status == .failed)
        #expect(standardFormats.requiredTestEvidence.missing.contains(
            "drc-foundry-rule-import-agent-envelope"
        ))
        #expect(report.diagnostics.contains {
            $0.code == "test-evidence-command-missing"
                && $0.nextActions.contains("fix-test-evidence:drc-foundry-rule-import-agent-envelope")
        })
        #expect(report.nextActions.contains("fix-test-evidence:drc-foundry-rule-import-agent-envelope"))
    }

    @Test func assessorRejectsRequiredTestEvidenceWhenCommandDoesNotRunDeclaredFilter() async throws {
        let assessor = XcircuitePlatformCapabilityReadinessAssessor()
        let baseline = try assessor.assess(
            runID: "test-evidence-baseline",
            generatedAt: "2026-06-28T00:00:00Z"
        )
        var invalidEvidence = baseline.testEvidence
        let evidenceIndex = try #require(invalidEvidence.firstIndex {
            $0.evidenceID == "drc-foundry-rule-import-agent-envelope"
        })
        invalidEvidence[evidenceIndex].invocation.onlyTesting =
            "DRCCLICoreTests/DRCCLIOptionsTests/otherTest()"
        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "test-evidence-filter-gap",
            generatedAt: "2026-06-28T00:00:00Z"
        )

        let report = assessor.assess(
            actionDomainSnapshot: snapshot,
            testEvidence: invalidEvidence
        )
        let standardFormats = try #require(report.milestones.first {
            $0.milestoneID == "standard-format-grounding"
        })

        #expect(report.status == .failed)
        #expect(report.summary.invalidTestEvidenceCount == report.summary.testEvidenceCount)
        #expect(report.summary.testEvidenceDiagnosticCount > 1)
        #expect(standardFormats.status == .failed)
        #expect(standardFormats.requiredTestEvidence.missing.contains(
            "drc-foundry-rule-import-agent-envelope"
        ))
        #expect(report.diagnostics.contains {
            $0.code == "test-evidence-command-filter-mismatch"
                && $0.nextActions.contains("fix-test-evidence:drc-foundry-rule-import-agent-envelope")
        })
        #expect(report.nextActions.contains("fix-test-evidence:drc-foundry-rule-import-agent-envelope"))
    }

    @Test func assessorRejectsRequiredTestEvidenceWithNonPositiveTimeout() async throws {
        let assessor = XcircuitePlatformCapabilityReadinessAssessor()
        let baseline = try assessor.assess(
            runID: "test-evidence-baseline",
            generatedAt: "2026-06-28T00:00:00Z"
        )
        var invalidEvidence = baseline.testEvidence
        let evidenceIndex = try #require(invalidEvidence.firstIndex {
            $0.evidenceID == "drc-foundry-rule-import-agent-envelope"
        })
        invalidEvidence[evidenceIndex].invocation.timeoutSeconds = 0
        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "test-evidence-timeout-gap",
            generatedAt: "2026-06-28T00:00:00Z"
        )

        let report = assessor.assess(
            actionDomainSnapshot: snapshot,
            testEvidence: invalidEvidence
        )

        #expect(report.status == .failed)
        #expect(report.summary.invalidTestEvidenceCount == report.summary.testEvidenceCount)
        #expect(report.diagnostics.contains {
            $0.code == "test-evidence-command-timeout-missing"
                && $0.nextActions.contains("fix-test-evidence:drc-foundry-rule-import-agent-envelope")
        })
    }

    @Test func assessorRejectsRequiredTestEvidenceWhoseTimeoutExceedsLimit() async throws {
        let assessor = XcircuitePlatformCapabilityReadinessAssessor()
        let baseline = try assessor.assess(
            runID: "test-evidence-baseline",
            generatedAt: "2026-06-28T00:00:00Z"
        )
        var invalidEvidence = baseline.testEvidence
        let evidenceIndex = try #require(invalidEvidence.firstIndex {
            $0.evidenceID == "drc-foundry-rule-import-agent-envelope"
        })
        invalidEvidence[evidenceIndex].invocation.timeoutSeconds = 121
        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "test-evidence-timeout-over-limit",
            generatedAt: "2026-06-28T00:00:00Z"
        )

        let report = assessor.assess(
            actionDomainSnapshot: snapshot,
            testEvidence: invalidEvidence
        )

        #expect(report.status == .failed)
        #expect(report.summary.invalidTestEvidenceCount == report.summary.testEvidenceCount)
        #expect(report.diagnostics.contains {
            $0.code == "test-evidence-command-timeout-missing"
                && $0.nextActions.contains("fix-test-evidence:drc-foundry-rule-import-agent-envelope")
        })
    }

    @Test func assessorRejectsRequiredTestEvidenceWithoutArtifactCoverage() async throws {
        let assessor = XcircuitePlatformCapabilityReadinessAssessor()
        let baseline = try assessor.assess(
            runID: "test-evidence-baseline",
            generatedAt: "2026-06-28T00:00:00Z"
        )
        var invalidEvidence = baseline.testEvidence
        let evidenceIndex = try #require(invalidEvidence.firstIndex {
            $0.evidenceID == "drc-foundry-rule-import-agent-envelope"
        })
        invalidEvidence[evidenceIndex].coveredArtifactKinds = []
        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "test-evidence-artifact-gap",
            generatedAt: "2026-06-28T00:00:00Z"
        )

        let report = assessor.assess(
            actionDomainSnapshot: snapshot,
            testEvidence: invalidEvidence
        )
        let standardFormats = try #require(report.milestones.first {
            $0.milestoneID == "standard-format-grounding"
        })

        #expect(report.status == .failed)
        #expect(standardFormats.status == .failed)
        #expect(standardFormats.requiredTestEvidence.missing.contains(
            "drc-foundry-rule-import-agent-envelope"
        ))
        #expect(report.diagnostics.contains {
            $0.code == "test-evidence-artifact-missing"
                && $0.nextActions.contains("fix-test-evidence:drc-foundry-rule-import-agent-envelope")
        })
        #expect(report.nextActions.contains("fix-test-evidence:drc-foundry-rule-import-agent-envelope"))
    }

    @Test func platformCapabilitySummaryRejectsMissingExecutionCounts() async throws {
        let json = """
        {
          "schemaVersion": 2,
          "reportID": "xcircuite-platform-capability-readiness",
          "status": "passed",
          "actionDomainRunID": "incomplete-readiness",
          "actionDomainGeneratedAt": "2026-06-28T00:00:00Z",
          "summary": {
            "milestoneCount": 0,
            "passedCount": 0,
            "partialCount": 0,
            "failedCount": 0,
            "domainCount": 0,
            "operationCount": 0,
            "implementedOperationCount": 0,
            "testEvidenceCount": 3
          },
          "milestones": [],
          "testEvidence": [],
          "diagnostics": [],
          "nextActions": []
        }
        """

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(
                XcircuitePlatformCapabilityReadinessReport.self,
                from: Data(json.utf8)
            )
        }
    }

    @Test func platformCapabilityTestEvidenceRejectsMissingRetainedArtifactList() async throws {
        let json = """
        {
          "evidenceID": "incomplete-evidence",
          "packagePath": "Xcircuite",
          "command": ["perl", "-e", "alarm shift; exec @ARGV", "30", "xcodebuild", "test", "-only-testing", "XcircuiteTests/Incomplete"],
          "testFilter": "XcircuiteTests/Incomplete",
          "coveredMilestoneIDs": ["standalone-local-signoff"],
          "coveredRequirementKinds": ["operation"],
          "coveredArtifactKinds": ["incomplete-artifact"]
        }
        """

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(
                XcircuitePlatformCapabilityTestEvidence.self,
                from: Data(json.utf8)
            )
        }
    }

    @Test func platformCapabilityCLIPrettyOutputPreservesContract() async throws {
        let json = try await XcircuiteFlowCLICommand.run(arguments: [
            "inspect-platform-capabilities",
            "--run-id",
            "pretty-capabilities",
            "--generated-at",
            "2026-06-28T03:04:05Z",
            "--pretty",
        ])
        let report = try JSONDecoder().decode(
            XcircuitePlatformCapabilityReadinessReport.self,
            from: Data(json.utf8)
        )

        #expect(json.contains("\n"))
        #expect(json.contains(#""testEvidence""#))
        #expect(report.actionDomainRunID == "pretty-capabilities")
        #expect(report.summary.failedCount == 5)
        #expect(report.status == .failed)
        #expect(report.nextActions.contains("implement-operation:lvs.waiver-review"))
        #expect(report.nextActions.contains("implement-operation:pex.metric-recovery-objective"))
        #expect(!report.nextActions.contains("complete-operation:drc.import-foundry-rule-seed"))
        #expect(report.nextActions.contains("run-test-evidence:xci-runtime-local-signoff-flow"))
    }

    @Test func platformCapabilityCLIAtomicallyRetainsReadinessReport() async throws {
        let outputURL = FileManager.default.temporaryDirectory
            .appending(path: "platform-capability-report-\(UUID().uuidString).json")
        defer {
            removeTemporaryEvidence(at: outputURL)
        }

        let json = try await XcircuiteFlowCLICommand.run(arguments: [
            "inspect-platform-capabilities",
            "--run-id",
            "retained-capabilities",
            "--generated-at",
            "2026-07-26T00:00:00Z",
            "--out",
            outputURL.path(percentEncoded: false),
            "--pretty",
        ])
        let returned = try JSONDecoder().decode(
            XcircuitePlatformCapabilityReadinessReport.self,
            from: Data(json.utf8)
        )
        let retained = try JSONDecoder().decode(
            XcircuitePlatformCapabilityReadinessReport.self,
            from: Data(contentsOf: outputURL)
        )

        #expect(retained == returned)
        #expect(retained.actionDomainRunID == "retained-capabilities")
    }

    @Test func platformCapabilityCLIRejectsUnknownOption() async throws {
        await #expect(throws: XcircuiteFlowCLIError.self) {
            _ = try await XcircuiteFlowCLICommand.run(arguments: [
                "inspect-platform-capabilities",
                "--unknown",
            ])
        }
    }

    @Test func platformCapabilityCommandIsExposedInHelpText() async throws {
        let commandHelp = try await XcircuiteFlowCLICommand.run(arguments: [
            "inspect-platform-capabilities",
            "--help",
        ])
        let globalHelp = try await XcircuiteFlowCLICommand.run(arguments: ["--help"])

        #expect(commandHelp.contains("inspect-platform-capabilities"))
        #expect(commandHelp.contains("--test-evidence"))
        #expect(commandHelp.contains("--out"))
        #expect(commandHelp.contains("registry-projected"))
        #expect(commandHelp.contains("--lineage-binding"))
        #expect(commandHelp.contains("--execute-tests"))
        #expect(globalHelp.contains("inspect-platform-capabilities"))
    }

    @Test func removingElectricalSignoffExposesMissingOperationAndGate() throws {
        var snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "missing-electrical",
            generatedAt: "2026-06-28T00:00:00Z"
        )
        let index = try #require(snapshot.domains.firstIndex { $0.domainID == "electrical-signoff" })
        snapshot.domains[index].operations.removeAll { $0.operationID == "electrical-signoff" }
        let report = XcircuitePlatformCapabilityReadinessAssessor().assess(actionDomainSnapshot: snapshot)
        for id in ["standalone-local-signoff", "agent-operable-design-loop", "post-layout-improvement-loop"] {
            let milestone = try #require(report.milestones.first { $0.milestoneID == id })
            #expect(milestone.requiredOperations.missing == ["electrical-signoff"])
            #expect(milestone.status == .failed)
            if id == "standalone-local-signoff" {
                #expect(milestone.requiredVerificationGates.missing == ["electrical-signoff"])
            }
        }
        #expect(report.nextActions.contains("add-operation:electrical-signoff"))
    }

    @Test func assessorReportsMissingDomainOperationArtifactAndGate() async throws {
        let snapshot = XcircuitePlanningActionDomainSnapshot(
            runID: "minimal-run",
            generatedAt: "2026-06-28T00:00:00Z",
            domains: [
                XcircuiteActionDomain(
                    domainID: "drc-signoff",
                    ownerPackages: ["DRCEngine"],
                    operations: [
                        XcircuiteActionDomainOperation(
                            operationID: "drc.run-native",
                            maturity: "implemented",
                            inputRefs: ["layout-ref"],
                            preconditions: ["layout-readable"],
                            effects: ["drc-result-produced"],
                            producedArtifacts: ["drc-report"],
                            verificationGates: ["artifact-integrity"],
                            reversible: true
                        ),
                    ]
                ),
            ]
        )

        let report = XcircuitePlatformCapabilityReadinessAssessor().assess(actionDomainSnapshot: snapshot)
        let standalone = try #require(report.milestones.first { $0.milestoneID == "standalone-local-signoff" })

        #expect(report.status == .failed)
        #expect(standalone.status == .failed)
        #expect(standalone.requiredDomains.missing.contains("layout-edit"))
        #expect(standalone.requiredOperations.missing.contains("simulation.run-analysis"))
        #expect(standalone.requiredArtifacts.missing.contains("simulation-summary"))
        #expect(standalone.requiredVerificationGates.missing.contains("simulation-summary"))
        #expect(report.diagnostics.contains {
            $0.code == "required-domain-missing"
                && $0.milestoneID == "standalone-local-signoff"
                && $0.nextActions.contains("add-domain:layout-edit")
        })
        #expect(report.nextActions.contains("add-operation:simulation.run-analysis"))
        #expect(report.nextActions.contains("add-artifact:simulation-summary"))
        #expect(report.nextActions.contains("add-verification-gate:simulation-summary"))
    }

    @Test func actionDomainSnapshotExposesSimulationContractsUsedByReadiness() async throws {
        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "action-domain-contract",
            generatedAt: "2026-06-28T00:00:00Z"
        )
        let simulation = try #require(snapshot.domains.first { $0.domainID == "simulation-analysis" })
        let operationIDs = Set(simulation.operations.map(\.operationID))

        #expect(simulation.ownerPackages.contains("CoreSpice"))
        #expect(simulation.ownerPackages.contains("Xcircuite"))
        #expect(operationIDs.isSuperset(of: [
            "simulation.import-spice",
            "simulation.run-analysis",
            "simulation.export-metric-report",
            "simulation.summarize-run",
            "simulation.metric-improvement-objective",
            "simulation.compare-post-layout",
        ]))
        #expect(simulation.operations.flatMap(\.producedArtifacts).contains("post-layout-comparison"))
        #expect(simulation.operations.flatMap(\.verificationGates).contains("human-review"))
        let metricImprovement = try #require(simulation.operations.first {
            $0.operationID == "simulation.metric-improvement-objective"
        })
        #expect(metricImprovement.maturity == .planned)
        #expect(metricImprovement.readinessState == .declared)
        #expect(!metricImprovement.candidateMutationExecutable)
        #expect(metricImprovement.inputRefs.contains("post-layout-metric-report"))
        #expect(metricImprovement.inputRefs.contains("source-netlist-ref"))
        #expect(metricImprovement.inputRefs.contains("optional-rejected-plan-history"))
        #expect(metricImprovement.producedArtifacts.contains("parameter-candidates"))
        #expect(metricImprovement.producedArtifacts.contains("candidate-plan"))
        #expect(metricImprovement.producedArtifacts.contains("numeric-repair-loop"))
        #expect(metricImprovement.verificationGates.contains("candidate-plan-verification"))
        #expect(metricImprovement.verificationGates.contains("simulation-metric-gate"))

        let pex = try #require(snapshot.domains.first { $0.domainID == "pex-extraction" })
        #expect(pex.ownerPackages.contains("PEXEngine"))
        #expect(pex.ownerPackages.contains("Xcircuite"))
        let metricRecovery = try #require(pex.operations.first {
            $0.operationID == "pex.metric-recovery-objective"
        })
        #expect(metricRecovery.maturity == .planned)
        #expect(metricRecovery.readinessState == .declared)
        #expect(!metricRecovery.candidateMutationExecutable)
        #expect(metricRecovery.inputRefs.contains("post-layout-metric-report"))
        #expect(metricRecovery.inputRefs.contains("pex-technology-ref"))
        #expect(metricRecovery.producedArtifacts.contains("planning-problem"))
        #expect(metricRecovery.verificationGates.contains("simulation-metric-gate"))
        #expect(metricRecovery.verificationGates.contains("native-drc"))

        let drc = try #require(snapshot.domains.first { $0.domainID == "drc-signoff" })
        let ruleSeedImport = try #require(drc.operations.first {
            $0.operationID == "drc.import-foundry-rule-seed"
        })
        #expect(ruleSeedImport.maturity == .planned)
        #expect(ruleSeedImport.readinessState == .declared)
        #expect(!ruleSeedImport.candidateMutationExecutable)
        #expect(ruleSeedImport.producedArtifacts.contains("layout-tech-database"))
        #expect(ruleSeedImport.producedArtifacts.contains("drc-foundry-rule-import-report"))
        #expect(ruleSeedImport.verificationGates.contains("deck-readiness"))
        #expect(ruleSeedImport.verificationGates.contains("import-coverage"))
    }

    private func snapshotWithOperation(
        _ operationID: String,
        maturity: String
    ) throws -> XcircuitePlanningActionDomainSnapshot {
        var snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "maturity-regression",
            generatedAt: "2026-06-28T00:00:00Z"
        )
        let domainIndex = try #require(snapshot.domains.firstIndex { domain in
            domain.operations.contains { $0.operationID == operationID }
        })
        let operationIndex = try #require(snapshot.domains[domainIndex].operations.firstIndex {
            $0.operationID == operationID
        })
        snapshot.domains[domainIndex].operations[operationIndex].maturity = try XcircuiteOperationMaturity(rawValue: maturity)
        return snapshot
    }

    private static let expectedDefaultTestEvidenceIDs: Set<String> = [
        "xci-logic-stage-evidence",
        "xci-rtl-verification-stage-evidence",
        "xci-dft-stage-evidence",
        "xci-physical-stage-evidence",
        "xci-timing-stage-evidence",
        "xci-electrical-signoff-stage-evidence",
        "xci-release-stage-evidence",
        "xci-runtime-local-signoff-flow",
        "xci-signoff-stage-artifact-gates",
        "xci-candidate-plan-verification-contract",
        "xci-risk-approval-review-contract",
        "drc-foundry-rule-import-agent-envelope",
        "xci-platform-readiness-contract",
        "xci-post-layout-comparison-gate",
        "xci-numeric-repair-loop-feedback",
    ]

    private static let expectedDefaultTestEvidence: [
        String: (scheme: String, testFilter: String, onlyTesting: String)
    ] = [
        "xci-logic-stage-evidence": (
            "Xcircuite-Package",
            "LogicEngineFlowStageExecutorTests",
            "XcircuiteTests/LogicEngineFlowStageExecutorTests"
        ),
        "xci-rtl-verification-stage-evidence": (
            "Xcircuite-Package",
            "RTLVerificationFlowStageExecutorTests",
            "XcircuiteTests/RTLVerificationFlowStageExecutorTests"
        ),
        "xci-dft-stage-evidence": (
            "Xcircuite-Package",
            "DFTFlowStageExecutorTests",
            "XcircuiteTests/DFTFlowStageExecutorTests"
        ),
        "xci-physical-stage-evidence": (
            "Xcircuite-Package",
            "PhysicalDesignFlowStageExecutorTests",
            "XcircuiteTests/PhysicalDesignFlowStageExecutorTests"
        ),
        "xci-timing-stage-evidence": (
            "Xcircuite-Package",
            "TimingHeadlessFlowTests",
            "XcircuiteTests/TimingHeadlessFlowTests"
        ),
        "xci-electrical-signoff-stage-evidence": (
            "Xcircuite-Package",
            "ElectricalSignoffFlowStageExecutorTests",
            "XcircuiteTests/ElectricalSignoffFlowStageExecutorTests"
        ),
        "xci-release-stage-evidence": (
            "Xcircuite-Package",
            "ReleaseFlowStageExecutorTests",
            "XcircuiteTests/ReleaseFlowStageExecutorTests"
        ),
        "xci-runtime-local-signoff-flow": (
            "Xcircuite-Package",
            "XcircuiteFlowRuntimeTests/runtimeProgressFollowStreamsLayoutDRCLVSPEXStages()",
            "XcircuiteTests/XcircuiteFlowRuntimeTests/runtimeProgressFollowStreamsLayoutDRCLVSPEXStages()"
        ),
        "xci-signoff-stage-artifact-gates": (
            "Xcircuite-Package",
            "SignoffFlowStageExecutorTests",
            "XcircuiteTests/SignoffFlowStageExecutorTests"
        ),
        "xci-candidate-plan-verification-contract": (
            "Xcircuite-Package",
            "XcircuiteFlowCLICandidateVerificationTests/requiresDispatchRequest()",
            "XcircuiteTests/XcircuiteFlowCLICandidateVerificationTests/requiresDispatchRequest()"
        ),
        "xci-risk-approval-review-contract": (
            "Xcircuite-Package",
            "XcircuiteCandidatePlanVerifierTests/recordedRiskApprovalPassesSyntheticApprovalGate()",
            "XcircuiteTests/XcircuiteCandidatePlanVerifierTests/recordedRiskApprovalPassesSyntheticApprovalGate()"
        ),
        "drc-foundry-rule-import-agent-envelope": (
            "DRCEngine-Package",
            "DRCCLIOptionsTests/foundryRuleImportCLIEmitsDecodableAgentEnvelope()",
            "DRCCLICoreTests/DRCCLIOptionsTests/foundryRuleImportCLIEmitsDecodableAgentEnvelope()"
        ),
        "xci-platform-readiness-contract": (
            "Xcircuite-Package",
            "XcircuitePlatformCapabilityReadinessTests",
            "XcircuiteTests/XcircuitePlatformCapabilityReadinessTests"
        ),
        "xci-post-layout-comparison-gate": (
            "Xcircuite-Package",
            "PostLayoutComparisonFlowStageExecutorTests/comparisonReportArtifactAndGatePass()",
            "XcircuiteTests/PostLayoutComparisonFlowStageExecutorTests/comparisonReportArtifactAndGatePass()"
        ),
        "xci-numeric-repair-loop-feedback": (
            "Xcircuite-Package",
            "XcircuiteDatabaseNumericRepairCandidateExecutorTests/terminalizesChildRunForMissingExactTarget()",
            "XcircuiteTests/XcircuiteDatabaseNumericRepairCandidateExecutorTests/terminalizesChildRunForMissingExactTarget()"
        ),
    ]

    private static let expectedDefaultUnverifiedDiagnosticCount = 26

    private func unverifiedDefaultTestEvidence() throws -> [XcircuitePlatformCapabilityTestEvidence] {
        let baseline = try XcircuitePlatformCapabilityReadinessAssessor().assess(
            runID: "passed-default-evidence",
            generatedAt: "2026-06-28T00:00:00Z"
        )
        return baseline.testEvidence
    }

    private func syntheticallyPassedExecutionEvidence(
        from report: XcircuitePlatformCapabilityReadinessReport
    ) -> [XcircuitePlatformCapabilityTestEvidence] {
        report.testEvidence.map { evidence in
            var value = evidence
            value.exitStatus = 0
            return value
        }
    }

    private func removeTemporaryEvidence(at url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            Issue.record("Failed to remove temporary evidence file: \(error.localizedDescription)")
        }
    }
}
