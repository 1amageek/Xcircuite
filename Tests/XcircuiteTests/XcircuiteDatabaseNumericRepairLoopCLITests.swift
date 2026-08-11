import Foundation
import Testing
import Xcircuite
import XcircuiteFlowCLISupport

@Suite("Xcircuite database numeric repair loop CLI")
struct XcircuiteDatabaseNumericRepairLoopCLITests {
    @Test func rejectsExecutionWithoutAuthenticatedDatabaseHost() async {
        do {
            _ = try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "run-numeric-repair-loop",
                    "--project-root",
                    "/tmp/xcircuite-database-numeric-repair-unavailable",
                    "--run-id",
                    "numeric-repair-parent",
                ],
                context: .unavailable
            )
            Issue.record("Expected database-bound numeric repair execution to be unavailable.")
        } catch XcircuiteFlowCLIError.databaseBoundCandidateExecutionUnavailable {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

}
