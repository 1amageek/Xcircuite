import Foundation
import Testing
import Xcircuite
import XcircuiteFlowCLISupport

@Suite("Parameter sweep CLI")
struct XcircuiteParameterSweepCLITests {
    private static let document = #"{"schemaVersion": 1, "author": {"kind": "agent", "identifier": "a"}, "completionRule": "run-all", "points": []}"#

    @Test("a sweep without an authenticated database host is refused")
    func rejectsExecutionWithoutDatabaseHost() async throws {
        let sweepURL = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteParameterSweepCLITests-\(UUID().uuidString).json"
        )
        try Data(Self.document.utf8).write(to: sweepURL, options: .atomic)
        defer {
            do {
                try FileManager.default.removeItem(at: sweepURL)
            } catch {
                Issue.record("Failed to remove the sweep definition: \(error)")
            }
        }
        await #expect {
            try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "run-parameter-sweep",
                    "--project-root", "/tmp/xcircuite-parameter-sweep-unavailable",
                    "--run-id", "parameter-sweep",
                    "--sweep", sweepURL.path(percentEncoded: false),
                    "--source-netlist-artifact-id", "netlist",
                    "--edit-context-request", "/tmp/unread.json",
                    "--runtime-config", "/tmp/unread.json",
                ],
                context: .unavailable
            )
        } throws: { error in
            guard case XcircuiteFlowCLIError.databaseBoundCandidateExecutionUnavailable = error else {
                return false
            }
            return true
        }
    }

    @Test("a definition cannot hide an unread, repeated or missing decision", arguments: [
        (#""points": []"#, #""points": [], "bounds": [1, 2]"#, XcircuiteAuthoredJSONError.unknownKey("bounds", location: "$")),
        (#""points": []"#, #""points": [], "points": []"#, .duplicateKey("points", location: "$")),
        (#""completionRule": "run-all", "#, "", .invalidValue(location: "$", reason: "The required key \"completionRule\" is missing.")),
        (#""points": []"#, #""points": [{"pointID": "a", "assignments": [{"target": {"instanceName": "R1", "parameterName": "r"}, "value": 1, "step": 2}]}]"#,
         .unknownKey("step", location: "$.points[0].assignments[0]")),
    ])
    func rejectsAmbiguousDefinition(
        original: String,
        replacement: String,
        expected: XcircuiteAuthoredJSONError
    ) throws {
        _ = try XcircuiteAuthoredJSONDecoder().decode(
            XcircuiteParameterSweepDefinition.self,
            from: Data(Self.document.utf8)
        )
        let altered = Self.document.replacingOccurrences(of: original, with: replacement)
        #expect(altered != Self.document)
        #expect(throws: expected) {
            try XcircuiteAuthoredJSONDecoder().decode(
                XcircuiteParameterSweepDefinition.self,
                from: Data(altered.utf8)
            )
        }
    }
}
