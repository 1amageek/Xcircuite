import Testing
import XcircuiteFlowCLISupport

@Suite("CLI responsibility boundary")
struct XcircuiteCLIResponsibilityBoundaryTests {
    @Test("commands that authored design decisions are unknown", arguments: [
        "generate-planning-problem",
        "validate-planning-problem",
        "audit-problem-translation",
        "generate-candidate-plan",
        "run-symbolic-planner-family",
        "export-symbolic-planner-problem",
        "run-symbolic-planner-solver",
        "validate-symbolic-planner-solver",
        "run-symbolic-planner-solver-family",
        "discover-installed-symbolic-planner-solvers",
        "compare-symbolic-planner-solver-family",
        "promote-symbolic-planner-solver-family-selection",
        "assess-symbolic-planner-solver-corpus",
        "symbolic-planner-feature-matrix",
        "import-symbolic-planner-plan",
        "generate-parameter-candidates",
        "synthesize-parameter-candidate-plan",
        "approve-candidate-plan-risk",
        "verify-candidate-plan",
        "execute-candidate-plan",
        "run-numeric-repair-loop",
        "generate-improvement-artifacts",
        "assess-verified-improvement-corpus",
        "run-selected-suggested-action",
        "write-opamp-evaluation-profile",
        "write-opamp-spec",
        "list-opamp-topologies",
        "size-opamp",
        "validate-opamp-simulation-decks",
        "run-opamp-simulation-decks",
        "extract-opamp-waveform-metrics",
        "merge-opamp-metric-extractions",
        "evaluate-opamp",
        "compare-opamp-post-layout",
    ])
    func removedCommandIsUnknown(_ command: String) async {
        await #expect {
            try await XcircuiteFlowCLICommand.run(arguments: [command])
        } throws: { error in
            guard case XcircuiteFlowCLIError.unknownCommand(command) = error else { return false }
            return true
        }
    }

    @Test("help lists no removed command")
    func helpListsNoRemovedCommand() async throws {
        let help = try await XcircuiteFlowCLICommand.run(arguments: ["--help"])
        #expect(help.contains("submit-design-change"))
        for word in ["planning", "planner", "candidate-plan", "numeric-repair", "opamp", "suggested-action"] {
            #expect(!help.contains(word), "Help still mentions \(word).")
        }
    }
}
