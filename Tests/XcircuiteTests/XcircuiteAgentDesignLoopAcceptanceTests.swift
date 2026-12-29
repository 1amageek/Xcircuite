import Testing
@testable import Xcircuite

@Suite("Agent design loop acceptance", .serialized)
struct XcircuiteAgentDesignLoopAcceptanceTests {
    @Test(
        "both sky130A corpora retain exact database-bound change-to-release lineages",
        .timeLimit(.minutes(5))
    )
    func sky130ARequiredLineages() async throws {
        let rtl = try await Sky130AgentLoopAcceptanceFixture().run()
        let dft = try await Sky130DFTAgentLoopAcceptanceFixture().run()
        let registry = try combinedRegistry(
            rtl.operationRegistry,
            dft.operationRegistry
        )
        let snapshot = try XcircuiteToolCapabilityDeclarationBuilder(
            operationRegistry: registry
        ).snapshot(
            runID: "sky130A-required-corpus-readiness",
            generatedAt: "2026-08-11T00:00:00Z"
        )
        let readiness = XcircuitePlatformCapabilityReadinessAssessor().assess(
            actionDomainSnapshot: snapshot,
            testEvidence: [],
            agentLoopLineageVerifications: [
                rtl.lineageVerification,
                dft.lineageVerification,
            ]
        )
        let milestone = try #require(readiness.milestones.first {
            $0.milestoneID == "agent-operable-design-loop"
        })

        #expect(rtl.mainRevision == rtl.candidateRevision)
        #expect(rtl.qualificationState == .behaviorallyVerified)
        #expect(rtl.operationReadiness == .behaviorallyVerified)
        #expect(rtl.candidateEntityCount > 0)
        #expect(rtl.verifiedStageCount == 9)
        #expect(rtl.dependencyEdgeCount == 1)
        #expect(rtl.dependencyArtifactCount == 1)

        #expect(dft.candidateRevision != dft.baseRevision)
        #expect(dft.protectedRevisionBeforePromotion == dft.baseRevision)
        #expect(dft.mainRevision == dft.candidateRevision)
        #expect(dft.targetFacetID.rawValue == "dft.design")
        #expect(dft.importStageID == "dft.scan-insertion")
        #expect(dft.verifiedStageIDs == Set([
            "rtl.lint",
            "logic.synthesize",
            "logic.equivalence",
            "dft.oracle-correlation",
            "physical.review",
            "timing.sta",
        ]))
        #expect(dft.importEvidenceBridgeRetained)
        #expect(dft.qualificationState == .behaviorallyVerified)

        #expect(readiness.summary.verifiedAgentLoopLineageCount == 2)
        let diagnosticCodes = Set(milestone.diagnostics.map(\.code))
        #expect(!diagnosticCodes.contains("agent-loop-lineage-unverified"))
        #expect(!diagnosticCodes.contains("agent-loop-lineage-verification-incomplete"))
        #expect(!diagnosticCodes.contains("agent-loop-lineage-registry-projection-mismatch"))
        #expect(!diagnosticCodes.contains("agent-loop-acceptance-corpus-missing"))
        #expect(!diagnosticCodes.contains("agent-loop-acceptance-corpus-ambiguous"))
        #expect(!diagnosticCodes.contains("agent-loop-acceptance-stage-coverage-incomplete"))
    }

    @Test(
        "all canonical P0 database facets round-trip through exact candidate revisions",
        .timeLimit(.minutes(2))
    )
    func canonicalP0DatabaseFacetRoundTrips() async throws {
        try await Sky130DFTAgentLoopAcceptanceFixture()
            .runCanonicalDomainDatabaseRoundTrips()
    }

    private func combinedRegistry(
        _ first: XcircuiteOperationRegistry,
        _ second: XcircuiteOperationRegistry
    ) throws -> XcircuiteOperationRegistry {
        var stageRegistrationsByKey: [
            XcircuiteOperationKey: XcircuiteFlowStageRegistration
        ] = [:]
        for registration in first.stageRegistrations + second.stageRegistrations {
            let key = registration.registration.key
            if let existing = stageRegistrationsByKey[key],
               existing != registration {
                throw XcircuiteAgentDesignLoopAcceptanceError
                    .conflictingStageRegistration(key)
            }
            stageRegistrationsByKey[key] = registration
        }
        return try XcircuiteOperationRegistry(
            stageRegistrations: Array(stageRegistrationsByKey.values),
            mutationRegistrations: first.mutationRegistrations
                + second.mutationRegistrations,
            stageThenImportRegistrations: first.stageThenImportRegistrations
                + second.stageThenImportRegistrations,
            behavioralEvidence: first.behavioralEvidence
                + second.behavioralEvidence,
            productionQualifications: first.productionQualifications
                + second.productionQualifications,
            blockers: first.blockers + second.blockers
        )
    }
}

private enum XcircuiteAgentDesignLoopAcceptanceError: Error {
    case conflictingStageRegistration(XcircuiteOperationKey)
}
