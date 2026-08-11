import Testing
import XcircuiteFlowCLISupport

@Suite("Planning CLI responsibility boundary")
struct XcircuitePlanningCLIBoundaryTests {
    @Test("legacy formulation commands cannot fabricate candidate actions")
    func legacyFormulationCommandsAreUnavailable() async {
        for command in [
            "formulate-repair-planning-problem",
            "formulate-signoff-repair-planning-problem",
        ] {
            do {
                _ = try await XcircuiteFlowCLICommand.run(arguments: [command])
                Issue.record("Legacy formulation command unexpectedly remained callable: \(command)")
            } catch let error as XcircuiteFlowCLIError {
                guard case .unknownCommand(let actualCommand) = error else {
                    Issue.record("Unexpected CLI error for \(command): \(error)")
                    continue
                }
                #expect(actualCommand == command)
            } catch {
                Issue.record("Unexpected error for \(command): \(error)")
            }
        }
    }
}
