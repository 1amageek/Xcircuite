import DesignFlowKernel
import Foundation
import Testing
import Xcircuite
import XcircuiteFlowCLISupport

@Suite(.timeLimit(.minutes(1)))
struct ProfileCLITests {
    @Test(arguments: [false, true])
    func runAndResumeUseActualProfileFactoryAndImmutableEvidence(_ bsim45: Bool) async throws {
        let fixture: ProfileFixture
        if bsim45 {
            fixture = try await ProfileFixture.make(deck: """
            exact BSIM45 CLI profile
            .include "model.sp"
            .options bsim4stressiterations=8
            VD supply 0 2
            RL supply d 1k
            VG g 0 1.2
            M1 d g 0 0 process l=1u w=10u
            .dc VG 1 1.2 .1
            .end
            """, library: ".model process nmos level=54 version=4.5 toxe=10n vth0=.7 u0=.05\n",
                logicalNames: ["process"], prepareRun: false)
        } else { fixture = try await ProfileFixture.make(prepareRun: false) }
        defer { fixture.remove() }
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
