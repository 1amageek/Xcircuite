import Foundation
import ReleaseCore
import Testing
import ToolQualification
import Xcircuite

@Suite("Release timing scope admission", .timeLimit(.minutes(2)))
struct ReleaseTimingScopeAdmissionTests {
    enum Analysis: String, CaseIterable, Sendable { case sta, signalIntegrity }
    enum RetainedReduction: String, CaseIterable, Sendable { case loss, empty, omitted }

    @Test("actual native cap-load completion cannot become distributed release authority",
          arguments: Analysis.allCases, RetainedReduction.allCases)
    func nativeCompletionRemainsNonWaivable(
        analysis: Analysis, retainedReduction: RetainedReduction
    ) async throws {
        let fixture = try await ReleaseTimingScopeFixture.make(
            analysis: analysis, retainedReduction: retainedReduction
        )
        defer { fixture.remove() }

        #expect(fixture.stage.status == .succeeded, "\(fixture.stage.diagnostics)")
        #expect(fixture.stage.gates.first?.status == .passed)
        #expect(fixture.actualReduction.isDistributedSignoffEvidence == false)
        #expect(fixture.actualReduction.collapsedIntraNetCapacitances.isEmpty
            == (retainedReduction == .empty))
        #expect(fixture.qualification.isQualified(at: fixture.evaluatedAt))
        #expect(fixture.qualification.scope.algorithmVersion
            != fixture.actualReduction.policyID)

        if analysis == .signalIntegrity && retainedReduction == .omitted {
            try await expectMissingSIReductionRefusal(fixture)
            return
        }

        let records = try await DefaultReleaseSignoffEvidenceAssembler().assemble(
            fixture.assemblyRequest, reading: fixture.store
        )
        let record = try #require(records.first)
        #expect(records.count == 1)
        #expect(record.disposition == .blocked)
        #expect(record.reason?.contains("distributed analysis scope") == true)
        if retainedReduction == .omitted {
            #expect(record.reason?.contains("omitted") == true)
        } else {
            #expect(record.reason?.contains(fixture.actualReduction.policyID) == true)
        }

        try await expectNonWaivable(fixture, records: records)
    }

    @Test("explicit approximation cannot borrow producer identity or admit malformed completed SI",
          arguments: [true, false], [false, true])
    func explicitScopeSurvivesProducerRebinding(retainsReduction: Bool, failedResult: Bool) async throws {
        let fixture = try await ReleaseTimingScopeFixture.make(
            analysis: .signalIntegrity, retainedReduction: retainsReduction ? .loss : .omitted,
            externalProducer: true, failedResult: failedResult
        )
        defer { fixture.remove() }
        if !retainsReduction && !failedResult {
            try await expectMissingSIReductionRefusal(fixture)
            return
        }
        let records = try await DefaultReleaseSignoffEvidenceAssembler().assemble(
            fixture.assemblyRequest, reading: fixture.store
        )
        let record = try #require(records.first)
        #expect(record.toolID == "scope-fixture.external")
        #expect(record.disposition == (retainsReduction ? .blocked : failedResult ? .failed : .passed))
        if retainsReduction { try await expectNonWaivable(fixture, records: records) }
    }

    @Test("failed retained native envelopes cannot waive an insufficient analysis scope",
          arguments: Analysis.allCases)
    func failedNativeScopeRemainsNonWaivable(analysis: Analysis) async throws {
        let fixture = try await ReleaseTimingScopeFixture.make(
            analysis: analysis, retainedReduction: .loss, failedResult: true
        )
        defer { fixture.remove() }
        #expect(fixture.stage.status == .succeeded)
        #expect(fixture.stage.gates.first?.status == .passed)
        let records = try await DefaultReleaseSignoffEvidenceAssembler().assemble(
            fixture.assemblyRequest, reading: fixture.store
        )
        #expect(records.first?.disposition == .blocked)
        try await expectNonWaivable(fixture, records: records)
    }

    private func expectNonWaivable(
        _ fixture: ReleaseTimingScopeFixture, records: [ReleaseSignoffEvidenceReference]
    ) async throws {
        let record = try #require(records.first)
        let signoff = try await fixture.signoff(records: records)
        let axis = try #require(signoff.payload.axisResults.first { $0.axis == record.axis })
        #expect(signoff.status == .blocked)
        #expect(axis.disposition == .blocked)
        #expect(axis.diagnosticCodes.contains("EVIDENCE_REPORTED_BLOCKED"))
        #expect(signoff.payload.bundle == nil)
        #expect(signoff.payload.passed == false)
        #expect(!signoff.diagnostics.contains(where: { $0.code.rawValue.hasPrefix("WAIVER_") }))
        #expect(!signoff.diagnostics.contains(where: { $0.code.rawValue.hasPrefix("PROCESS_QUALIFICATION_") }))
    }

    private func expectMissingSIReductionRefusal(_ fixture: ReleaseTimingScopeFixture) async throws {
        do {
            _ = try await DefaultReleaseSignoffEvidenceAssembler().assemble(
                fixture.assemblyRequest, reading: fixture.store)
            Issue.record("Release intake accepted malformed completed SI without reduction.")
        } catch let error as ReleaseSignoffEvidenceAssemblyError {
            guard case .invalidArtifact(let reason) = error else { throw error }
            #expect(reason.contains(ReleaseTimingScopeFixture.missingSIReductionReason))
        }
    }
}
