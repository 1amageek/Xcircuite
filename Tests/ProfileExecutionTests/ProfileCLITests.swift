import DesignFlowKernel
import Foundation
import Testing
import Xcircuite
import XcircuiteFlowCLISupport

@Suite(.timeLimit(.minutes(1)))
struct ProfileCLITests {
    @Test func runAndResumeUseActualProfileFactoryAndImmutableEvidence() async throws {
        let fixture = try await ProfileFixture.make(prepareRun: false); defer { fixture.remove() }
        let input = try fixture.write(fixture.request())
        let pending = try fixture.write(fixture.request(expected: fixture.circuit.binding.reference.digest), name: "pending.json")
        let runtime = XcircuiteFlowRuntimeSpec(executors: [
            .profileSimulation(.init(stageID: "simulation.profile", requestInput: .path(input.path))),
            .profileSimulation(.init(stageID: "simulation.pending", requestInput: .path(pending.path)))])
        let run = XcircuiteFlowRunSpec(runID: fixture.runID, intent: "CLI prepared profile", stages: [
            .init(stageID: "simulation.profile", displayName: "Profile simulation"),
            .init(stageID: "simulation.pending", displayName: "Pending configuration")])
        let runtimeURL = try fixture.write(runtime, name: "runtime.json"), runURL = try fixture.write(run, name: "run.json")
        let output = try await XcircuiteFlowCLICommand.run(arguments: ["run", "--project-root", fixture.root.path,
            "--runtime-config", runtimeURL.path, "--run-spec", runURL.path])
        let result = try JSONDecoder().decode(FlowRunResult.self, from: Data(output.utf8))
        #expect(result.status == .blocked && result.stages.first?.status == .succeeded, "\(output)")
        let resumed = try await XcircuiteFlowCLICommand.run(arguments: ["resume-run", "--project-root", fixture.root.path,
            "--runtime-config", runtimeURL.path, "--run-id", fixture.runID])
        let resume = try JSONDecoder().decode(FlowRunResumeResult.self, from: Data(resumed.utf8))
        #expect(resume.result.status == .blocked && resume.result.stages.first?.status == .succeeded, "\(resumed)")
        #expect(XcircuiteFlowCLICommand.runHelpText.contains("--database-host-config"))
        let ledger = try await fixture.store.loadRunLedger(runID: fixture.runID)
        #expect(ledger.stages.first?.artifacts.contains { $0.logicalID == "profile-execution-record" } == true)
    }
}
