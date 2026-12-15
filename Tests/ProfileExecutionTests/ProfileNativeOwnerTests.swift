import CoreSpice
import CoreSpiceIO
import Foundation
import Testing
@testable import Xcircuite

@Suite(.timeLimit(.minutes(1)))
struct ProfileNativeOwnerTests {
    @Test(arguments: [false, true])
    func classicalMOSUsesTheSelectedSourceAndConsumedOwner(_ transient: Bool) async throws {
        let fixture = try await ProfileFixture.make(deck: """
        Classical MOS profile owner
        .include "model.sp"
        VD supply 0 2
        RL supply d 1k
        VG g 0 \(transient ? "sin(1.2 .01 10Meg)" : "1.2") ac 1
        M1 d g 0 0 process l=1u w=10u
        \(transient ? ".tran 10p 100p" : ".dc VG 1 1.5 .25")
        .end
        """, library: ".model process nmos level=1 vto=.7 kp=50u\n",
            logicalNames: ["process"])
        defer { fixture.remove() }
        let prepared = try await ProfileSPICEPreparation(projectRoot: fixture.root, workspaceSession: nil,
            preparing: SPICESimulationPreparer(), nativePreparing: SPICENativeSimulation())
            .prepare(fixture.request(), stageID: "level1-owner")
        defer { prepared.resources.close() }
        let receipt = try #require(prepared.record.mosPreparationReceipts.first)
        #expect(receipt.identity.resolved.release == .level1 && receipt.coldSetupCount == 1)
        #expect(prepared.observation.mappings.first?.name == "process")
        #expect(prepared.observation.mappings.first?.occurrenceID == 1)
        let output = try await SPICENativeSimulation().execute(try prepared.domain.take(), cancellation: .init())
        let model = try #require(output.executedModels.first { $0.instanceName.lowercased() == "m1" })
        #expect(model.mosPreparation?.identity == receipt.identity)
        #expect(model.mosPreparation?.coldSetupCount == 1)
        #expect(model.completedPointCount == output.waveform.pointCount && output.waveform.pointCount >= 3)
        #expect(throws: ProfileExecutionError.preparationMismatch("native owner already consumed")) {
            let rejected = try prepared.domain.take()
            _ = consume rejected
        }
    }

    @Test func selectedMOSSourceAndSingleUseOwnerSurviveCopyableTransport() async throws {
        let settings = ProfileSPICESettings()
        #expect(settings.maximumSavedScalars == ProfileSPICESettings.defaultMaximumSavedScalars)
        let fixture = try await selectedMOSFixture()
        defer { fixture.remove() }
        let prepared = try await ProfileSPICEPreparation(projectRoot: fixture.root, workspaceSession: nil,
            preparing: SPICESimulationPreparer(), nativePreparing: SPICENativeSimulation())
            .prepare(fixture.request(), stageID: "mos-owner")
        defer { prepared.resources.close() }
        let receipt = try #require(prepared.record.mosPreparationReceipts.first)
        #expect(receipt.coldSetupCount == 1)
        #expect(prepared.observation.mappings.map(\.name) == ["metal.1"])
        #expect(prepared.observation.mappings.first?.occurrenceID == 1)
        #expect(prepared.observation.evaluationProvenance?.seed == 0)
        #expect(prepared.observation.evaluationProvenance?.roots.isEmpty == false)
        let holder = await withTaskGroup(of: ProfileNativeSimulationOwner.self) { group in
            group.addTask { prepared.domain }
            return await group.next()!
        }
        let output = try await SPICENativeSimulation().execute(try holder.take(), cancellation: .init())
        #expect(output.waveform.pointCount == 3)
        #expect(output.executedModels.first { $0.instanceName.lowercased() == "m1" }?.mosPreparation?.coldSetupCount == 1)
        #expect(throws: ProfileExecutionError.preparationMismatch("native owner already consumed")) {
            let rejected = try holder.take()
            _ = consume rejected
        }
    }

    @Test func explicitLargerScalarCeilingDoesNotRequestAnEnvelope() async throws {
        let settings = ProfileSPICESettings(maximumSavedScalars: 1_000_000)
        #expect(settings.maximumLiveBytes == 134_217_728)
        #expect(settings.maximumTemporaryBytes == 134_217_728)
        #expect(try JSONDecoder().decode(ProfileSPICESettings.self,
            from: JSONEncoder().encode(settings)).maximumSavedScalars == 1_000_000)
        let fixture = try await selectedMOSFixture()
        defer { fixture.remove() }
        let prepared = try await ProfileSPICEPreparation(projectRoot: fixture.root, workspaceSession: nil,
            preparing: SPICESimulationPreparer(), nativePreparing: SPICENativeSimulation())
            .prepare(fixture.request(settings: settings), stageID: "mos-result-capacity")
        defer { prepared.resources.close() }
        let output = try await SPICENativeSimulation().execute(try prepared.domain.take(), cancellation: .init())
        #expect(output.waveform.pointCount == 3)
        #expect(output.executedModels.first { $0.instanceName.lowercased() == "m1" }?.mosPreparation?.coldSetupCount == 1)
    }

    @Test(arguments: [1_000_000, 4_000_000])
    func defaultSolveBudgetStopsBeforeOutputGrowth(_ scalarLimit: Int) async throws {
        let settings = ProfileSPICESettings(maximumLiveBytes: 100 * 1024 * 1024,
            maximumSavedScalars: scalarLimit)
        try await checkTrace(settings, expected: .solveLimit)
    }

    @Test(arguments: [TraceOutcome.scalarLimit, .complete, .storageLimit])
    func actualTraceGrowthCannotRaiseJointResourceBudget(_ expected: TraceOutcome) async throws {
        let settings = ProfileSPICESettings(
            maximumLiveBytes: UInt64(expected == .storageLimit ? 64 : 100) * 1024 * 1024,
            maximumAcceptedSteps: 500_000, maximumSolveAttempts: 2_000_000,
            maximumNewtonIterations: 5_000_000,
            maximumSavedScalars: expected == .scalarLimit ? 1_000_000 : 4_000_000)
        try await checkTrace(settings, expected: expected)
    }

    enum TraceOutcome: Sendable {
        case solveLimit, scalarLimit, complete, storageLimit
    }

    private func checkTrace(_ settings: ProfileSPICESettings, expected: TraceOutcome) async throws {
        let fixture = try await ProfileFixture.make(deck: """
        growing trace
        .include "model.sp"
        R1 out 0 metal
        C1 out 0 1u
        .ic V(out)=2
        .tran 1u 100m UIC
        .end
        """)
        defer { fixture.remove() }
        let prepared = try await ProfileSPICEPreparation(projectRoot: fixture.root, workspaceSession: nil,
            preparing: SPICESimulationPreparer(), nativePreparing: SPICENativeSimulation())
            .prepare(fixture.request(settings: settings), stageID: "growing-result-capacity")
        defer { prepared.resources.close() }
        let domain = try prepared.domain.take()
        do {
            let result = try await SPICENativeSimulation().execute(domain, cancellation: .init())
            #expect(expected == .complete)
            #expect(result.statistics.savedScalars == 1_000_002)
        } catch let failure as SPICENativeExecutionError {
            switch expected {
            case .solveLimit, .scalarLimit:
                guard case .numerical(let cause) = failure, let error = cause as? TransientExecutionError,
                      case .limitExceeded(let resource, let limit, let requested) = error else { throw failure }
                if expected == .solveLimit {
                    #expect(resource == "solveAttempts" && limit == 200_000 && requested == 200_001)
                } else {
                    #expect(resource == "savedScalars" && limit == 1_000_000 && requested == 1_000_002)
                }
            case .storageLimit:
                guard case .resource(let cause) = failure,
                      let resource = cause as? SPICESimulationResources.ResourceError,
                      case .storageLimit = resource else { throw failure }
            case .complete:
                throw failure
            }
        }
    }

    @Test func schemaOneRejectsUnrepresentableSchedule() async throws {
        let fixture = try await ProfileFixture.make(deck: """
        AC profile
        .include "model.sp"
        V1 in 0 1 ac 1
        R1 in 0 1k
        .ac lin 3 1k 10k
        .end
        """)
        defer { fixture.remove() }
        let preparation = ProfileSPICEPreparation(projectRoot: fixture.root, workspaceSession: nil,
            preparing: SPICESimulationPreparer(), nativePreparing: SPICENativeSimulation())
        await #expect(throws: ProfileExecutionError.unsupportedScope("Schema 1 simulation requires OP, DC or transient analysis")) {
            _ = try await preparation.prepare(fixture.request(), stageID: "unsupported-analysis")
        }
    }

    @Test func unboundLegacyFamilyPreservesItsDeclaration() async throws {
        let library = """
        * selected and unused declarations
        .model metal.1 NMOS level=49 version=3.3.0 lmin=0.1u lmax=2u wmin=1u wmax=20u vth0=0.4 u0=500 tox=10n
        .model metal.2 NMOS level=49 version=3.3.0 lmin=3u lmax=5u wmin=1u wmax=20u vth0=0.9 u0=500 tox=10n
        .model unused NMOS level=54 version=4.5 vth0={unused_missing}
        """
        let deck = """
        selected MOS owner
        .include "model.sp"
        VD d 0 1
        VG g 0 1
        M1 d g 0 0 metal l=1u w=10u
        .dc VG 0.5 1.0 0.25
        .end
        """
        let fixture = try await ProfileFixture.make(deck: deck, library: library,
            logicalNames: ["metal.1", "metal.2", "unused"])
        defer { fixture.remove() }
        let preparation = ProfileSPICEPreparation(projectRoot: fixture.root, workspaceSession: nil,
            preparing: SPICESimulationPreparer(), nativePreparing: SPICENativeSimulation())
        do {
            let prepared = try await preparation.prepare(fixture.request(), stageID: "legacy-family")
            prepared.resources.close()
            Issue.record("Prepared an unbound level 49 family")
        } catch let error as SPICESimulationPreparationError {
            guard case .resolution(.osdiBindingRequired(let level, let version, let source), nil) = error
            else { throw error }
            #expect(level == 49 && version == "3.3.0")
            // The pinned profile checks the last family card before filtering by geometry.
            #expect(source.line == 3)
            #expect(source.path == "model")
            #expect(fixture.profile.sources.first?.key == source.path)
            #expect(fixture.profile.sources.first?.logicalRoute == "model.sp")
            let causes = ProfileExecutionFailureClassifier().causes(error)
            #expect(causes.map(\.code) == ["SPICE_RESOLUTION_FAILED", "MOS_OSDI_BINDING_REQUIRED"])
        }
    }

    private func selectedMOSFixture() async throws -> ProfileFixture {
        let library = """
        * selected and unused declarations
        .model metal.1 NMOS level=1 vto=0.4 kp=50u
        .model metal.2 NMOS level=1 vto=0.9 kp=50u
        .model unused NMOS level=54 version=4.5 vth0={unused_missing}
        """
        let deck = """
        selected MOS owner
        .include "model.sp"
        VD d 0 1
        VG g 0 1
        M1 d g 0 0 metal.1 l=1u w=10u
        .dc VG 0.5 1.0 0.25
        .end
        """
        return try await ProfileFixture.make(deck: deck, library: library,
            logicalNames: ["metal.1", "metal.2", "unused"])
    }

}
