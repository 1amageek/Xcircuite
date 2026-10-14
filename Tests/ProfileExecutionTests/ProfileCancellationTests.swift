import CoreSpice
import DesignFlowKernel
import Foundation
import Synchronization
import Testing
@testable import Xcircuite

private final class JoiningExecution: SPICENativeExecuting {
    private struct State { var started = false; var ended = false; var nativeTokenCancelled = false }
    private let state = Mutex(State())
    var started: Bool { state.withLock { $0.started } }
    var ended: Bool { state.withLock { $0.ended } }
    func noteDispatch() { state.withLock { $0.started = true } }
    var nativeTokenCancelled: Bool { state.withLock { $0.nativeTokenCancelled } }
    func execute(_ prepared: consuming PreparedNativeSPICESimulation, cancellation: CancellationToken) async throws(SPICENativeExecutionError) -> SPICENativeSimulationOutput {
        state.withLock { $0.started = true }
        defer { state.withLock { $0.ended = true; $0.nativeTokenCancelled = cancellation.isCancelled } }
        do {
            while true { try await Task.sleep(for: .milliseconds(10)) }
        } catch { throw .cancelled }
    }
}
private struct MutatingSimulationExecution: SPICENativeExecuting {
    let root: URL
    func execute(_ prepared: consuming PreparedNativeSPICESimulation, cancellation: CancellationToken) async throws(SPICENativeExecutionError) -> SPICENativeSimulationOutput {
        do {
            let directory = root.appending(path: ".xcircuite/runs/profile-run/stages/simulation.profile")
            let files = try FileManager.default.subpathsOfDirectory(atPath: directory.path)
            guard files.contains(where: { $0.hasSuffix("profile-preparation.json") }),
                  files.contains(where: { $0.hasSuffix("profile-matched-inputs.json") }) else { throw SPICENativeExecutionError.invalidOutput }
            try Data("changed after match".utf8).write(to: root.appending(path: "model.sp"))
            return try await SPICENativeSimulation().execute(consume prepared, cancellation: cancellation)
        } catch let error as SPICENativeExecutionError { throw error }
        catch { throw .binding(error) }
    }
}
@Suite(.timeLimit(.minutes(1)))
struct ProfileCancellationTests {
    @Test func contextCancellationJoinsExecutionBeforeReturn() async throws {
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let execution = JoiningExecution()
        let task = Task { try await fixture.execute(fixture.request(), executing: execution) }
        for _ in 0..<500 where !execution.started { try await Task.sleep(for: .milliseconds(10)) }
        #expect(execution.started)
        _ = try await fixture.store.persistCancellationRequest(.init(runID: fixture.runID, requestedBy: "fixture", reason: "cancel numerical execution"))
        await #expect(throws: FlowRunCancellationError.self) { _ = try await task.value }
        #expect(execution.ended)
        #expect(execution.nativeTokenCancelled)
    }
    @Test func retainedCancellationRefusesDispatchAndCancelsNativeToken() async throws {
        let fixture = try await ProfileFixture.make()
        defer { fixture.remove() }
        _ = try await fixture.store.persistCancellationRequest(.init(runID: fixture.runID,
            requestedBy: "fixture", reason: "cancel before native dispatch"))
        let token = CancellationToken()
        let execution = JoiningExecution()
        await #expect(throws: FlowRunCancellationError.self) {
            _ = try await ProfileExecutionCancellation().execute(context: fixture.context,
                onCancel: { token.cancel() }) {
                execution.noteDispatch()
                return "unexpected dispatch"
            }
        }
        #expect(!execution.started)
        #expect(token.isCancelled)
    }

    @Test func immutablePreparationAndMatchExistBeforeSameOwnerExecution() async throws {
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let stage = try await fixture.execute(fixture.request(), executing: MutatingSimulationExecution(root: fixture.root))
        #expect(stage.status == .succeeded, "\(stage.diagnostics)")
        let record = try await fixture.decode(ProfileExecutionRecord.self, stage: stage, logicalID: "profile-execution-record")
        let library = try #require(stage.artifacts.first { $0.reference == fixture.profile.sources[0].binding.reference })
        let bytes = try await fixture.store.verifiedData(for: library)
        #expect(String(decoding: bytes, as: UTF8.self).contains(".model metal"))
        #expect(library.producer == fixture.profile.sources[0].binding.producer)
        #expect(record.completed)
    }
}
