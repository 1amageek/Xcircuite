import CoreSpice
import CoreSpiceIO
import Foundation
import Testing
@testable import Xcircuite

@Suite(.timeLimit(.minutes(1)))
struct ProfileNativeOwnerTests {
    @Test(arguments: [false, true])
    func exactBSIM45UsesTheSelectedSourceAndConsumedOwner(_ transient: Bool) async throws {
        let fixture = try await ProfileFixture.make(deck: """
        exact BSIM45 profile owner
        .include "model.sp"
        .options bsim4stressiterations=8
        VD supply 0 2
        RL supply d 1k
        VG g 0 \(transient ? "sin(1.2 .01 10Meg)" : "1.2") ac 1
        M1 d g 0 0 process l=1u w=10u nf=2 m=3 trnqsmod=1
        \(transient ? ".tran 10p 100p" : ".dc VG 1 1.5 .25")
        .end
        """, library: ".model process nmos level=54 version=4.5 toxe=10n vth0=.7 u0=.05\n",
            logicalNames: ["process"])
        defer { fixture.remove() }
        let prepared = try await ProfileSPICEPreparation(projectRoot: fixture.root, workspaceSession: nil,
            preparing: SPICESimulationPreparer(), nativePreparing: SPICENativeSimulation())
            .prepare(fixture.request(), stageID: "bsim45-owner")
        defer { prepared.resources.close() }
        let receipt = try #require(prepared.record.mosPreparationReceipts.first)
        #expect(receipt.identity.resolved.release == .bsim4_4_5 && receipt.coldSetupCount == 1)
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

    @Test func actualTraceGrowthCannotRaiseJointResourceBudget() async throws {
        // Named IO/frontend envelopes consume 96 MiB before source and execution storage.
        let settings = ProfileSPICESettings(maximumLiveBytes: 100 * 1024 * 1024,
            maximumSavedScalars: 1_000_000)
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
        do {
            _ = try await SPICENativeSimulation().execute(try prepared.domain.take(), cancellation: .init())
            Issue.record("Actual trace capacity exceeded the unchanged shared live-byte budget")
        } catch let failure as SPICENativeExecutionError {
            guard case .resource(let cause) = failure,
                  let resource = cause as? SPICESimulationResources.ResourceError,
                  case .storageLimit = resource else { throw failure }
        }
    }

    private func selectedMOSFixture() async throws -> ProfileFixture {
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
        return try await ProfileFixture.make(deck: deck, library: library,
            logicalNames: ["metal.1", "metal.2", "unused"])
    }

}
