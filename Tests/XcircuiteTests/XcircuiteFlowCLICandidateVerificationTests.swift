import Foundation
import Testing
import Xcircuite
import XcircuiteFlowCLISupport

@Suite("Xcircuite candidate verification CLI")
struct XcircuiteFlowCLICandidateVerificationTests {
    @Test("legacy post-execution verifier fails before workspace access")
    func legacyPostExecutionVerifierFailsClosed() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteLegacyVerification-\(UUID().uuidString)"
        )
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)

        await #expect(
            throws: XcircuiteCandidatePlanVerificationError
                .databaseBoundVerificationRequired
        ) {
            _ = try await XcircuiteCandidatePlanVerifier(
                workspaceStore: store,
                artifactStore: XcircuitePlanningArtifactStore(
                    workspaceStore: store
                )
            ).verifyCandidatePlan(
                request: XcircuiteCandidatePlanVerificationRequest(
                    runID: "legacy-verification",
                    verificationMode: "post-execution"
                ),
                projectRoot: root
            )
        }
        #expect(!FileManager.default.fileExists(atPath: root.path()))
    }

    @Test("verification CLI requires an exact typed dispatch request")
    func requiresDispatchRequest() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteFlowCLICandidateVerificationTests-\(UUID().uuidString)"
        )
        defer { remove(root) }

        do {
            _ = try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "verify-candidate-plan",
                    "--project-root", root.path(percentEncoded: false),
                ],
                context: .unavailable
            )
            Issue.record("A dispatch request is required.")
        } catch let error as XcircuiteFlowCLIError {
            guard case .missingOption(let option) = error else {
                Issue.record("Expected a missing option error, received \(error).")
                return
            }
            #expect(option == "--dispatch-request")
        }
        #expect(!FileManager.default.fileExists(atPath: root.path()))
    }

    @Test("verification CLI rejects malformed dispatch JSON before workspace access")
    func rejectsMalformedDispatchRequest() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteFlowCLICandidateVerificationTests-\(UUID().uuidString)"
        )
        let inputRoot = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteFlowCLICandidateVerificationInputs-\(UUID().uuidString)"
        )
        defer {
            remove(root)
            remove(inputRoot)
        }
        try FileManager.default.createDirectory(
            at: inputRoot,
            withIntermediateDirectories: true
        )
        let requestURL = inputRoot.appending(path: "dispatch-request.json")
        let runtimeURL = inputRoot.appending(path: "runtime.json")
        try Data(#"{"schemaVersion":0}"#.utf8).write(
            to: requestURL,
            options: .atomic
        )
        try Data(#"{"schemaVersion":7,"executors":[]}"#.utf8).write(
            to: runtimeURL,
            options: .atomic
        )

        do {
            _ = try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "verify-candidate-plan",
                    "--project-root", root.path(percentEncoded: false),
                    "--dispatch-request", requestURL.path(percentEncoded: false),
                    "--runtime-config", runtimeURL.path(percentEncoded: false),
                ],
                context: .unavailable
            )
            Issue.record("Malformed verification input must fail.")
        } catch let error as XcircuiteFlowCLIError {
            guard case .readFailed(let reason) = error else {
                Issue.record("Expected a typed read failure, received \(error).")
                return
            }
            #expect(reason.contains("--dispatch-request"))
        }
        #expect(!FileManager.default.fileExists(atPath: root.path()))
    }

    @Test("verification help exposes only the common dispatcher contract")
    func helpDescribesCommonDispatcher() async throws {
        let output = try await XcircuiteFlowCLICommand.run(
            arguments: ["verify-candidate-plan", "--help"],
            context: .unavailable
        )

        #expect(output.contains("--dispatch-request"))
        #expect(output.contains("--runtime-config"))
        #expect(output.contains("never invokes a verification engine"))
        #expect(!output.contains("--mode"))
        #expect(!output.contains("candidate-plan-artifact-id"))
    }

    private func remove(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path()) else {
            return
        }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            Issue.record("Failed to remove fixture: \(error.localizedDescription)")
        }
    }
}
