import Foundation
import CircuiteFoundation
import Testing
import Xcircuite
import XcircuiteFlowCLISupport
import DesignFlowKernel

@Suite("Xcircuite candidate plan executor")
struct XcircuiteCandidatePlanExecutorTests {
    @Test func candidatePlanExecutionStepEncodesExactArtifactBindings() async throws {
        let artifact = try fixtureArtifactBinding(
            artifactID: "step-report",
            path: ".xcircuite/runs/run-step/planning/report.json",
            kind: .report,
            format: .json,
            sha256: String(repeating: "b", count: 64),
            byteCount: 9,
            role: .output
        )
        let step = XcircuiteCandidatePlanExecutionStepResult(
            stepID: "step-1",
            order: 1,
            actionID: "action-1",
            domainID: "simulation-analysis",
            operationID: "simulation.run",
            status: "executed",
            artifactBindings: [artifact]
        )

        let encoded = try JSONEncoder().encode(step)
        let encodedObject = try #require(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        #expect(encodedObject["schemaVersion"] as? Int == 3)
        #expect(encodedObject["artifactBindings"] != nil)
        #expect(encodedObject["artifactReferences"] == nil)
        #expect(encodedObject["artifactRefs"] == nil)

        let decoded = try JSONDecoder().decode(
            XcircuiteCandidatePlanExecutionStepResult.self,
            from: encoded
        )
        #expect(decoded.schemaVersion == 3)
        #expect(decoded.artifactBindings == [artifact])
        #expect(decoded.artifactReferences == [artifact.reference])
    }

    @Test func candidatePlanExecutionStepRejectsUnsupportedSchemaVersion() async throws {
        let payload = Data("""
        {
          "schemaVersion": 2
        }
        """.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(
                XcircuiteCandidatePlanExecutionStepResult.self,
                from: payload
            )
        }
    }

    @Test func candidatePlanExecutionEncodesExactArtifactBindings() async throws {
        let artifact = try fixtureArtifactBinding(
            artifactID: "execution-report",
            path: ".xcircuite/runs/run-artifact/planning/report.json",
            kind: .report,
            format: .json,
            sha256: String(repeating: "a", count: 64),
            byteCount: 7,
            role: .output
        )
        let execution = XcircuiteCandidatePlanExecution(
            runID: "run-artifact",
            problemID: "problem-artifact",
            planID: "plan-artifact",
            status: "executed",
            candidatePlanRef: try fixtureArtifactReference(
                artifactID: "candidate-plan",
                path: ".xcircuite/runs/run-artifact/planning/candidate-plan.json",
                kind: .other,
                format: .json
            ),
            stepResults: [],
            artifactBindings: [artifact],
            diagnostics: [],
            nextActions: []
        )

        let encoded = try JSONEncoder().encode(execution)
        let encodedObject = try #require(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        #expect(encodedObject["schemaVersion"] as? Int == 3)
        #expect(encodedObject["artifactBindings"] != nil)
        #expect(encodedObject["artifactReferences"] == nil)
        #expect(encodedObject["artifactRefs"] == nil)

        let decoded = try JSONDecoder().decode(
            XcircuiteCandidatePlanExecution.self,
            from: encoded
        )
        #expect(decoded.artifactBindings == [artifact])
        #expect(decoded.artifactReferences == [artifact.reference])
    }

    @Test func candidatePlanExecutionRejectsUnsupportedSchemaVersion() async throws {
        let payload = Data("""
        {
          "schemaVersion": 2
        }
        """.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(XcircuiteCandidatePlanExecution.self, from: payload)
        }
    }

    @Test func executeCandidatePlanCLIRejectsLegacyWorkspaceMutation() async throws {
        let root = try makeTemporaryRoot("candidate-plan-execute-cli-unavailable")
        defer { removeTemporaryRoot(root) }

        do {
            _ = try await XcircuiteFlowCLICommand.run(arguments: [
                "execute-candidate-plan",
                "--project-root",
                root.path(percentEncoded: false),
                "--run-id",
                "run-1",
            ])
            Issue.record("Expected database-bound candidate execution to be required.")
        } catch XcircuiteFlowCLIError.databaseBoundCandidateExecutionUnavailable {
            #expect(!FileManager.default.fileExists(
                atPath: root.appending(path: ".xcircuite").path(percentEncoded: false)
            ))
        } catch {
            Issue.record("Unexpected CLI error: \(String(describing: error))")
        }
    }

    private func makeTemporaryRoot(_ name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteCandidatePlanExecutorTests-\(name)-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        return root
    }

    private func removeTemporaryRoot(_ root: URL) {
        guard FileManager.default.fileExists(atPath: root.path()) else {
            return
        }
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove temporary root: \(error)")
        }
    }
}
