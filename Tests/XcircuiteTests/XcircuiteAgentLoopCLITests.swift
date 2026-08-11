import CircuiteFoundation
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import Testing
import Xcircuite
import XcircuiteFlowCLISupport

@Suite("xcircuite-flow agent loop", .timeLimit(.minutes(2)))
struct XcircuiteAgentLoopCLITests {
    @Test func inspectDatabaseMountsReturnsCanonicalSecretFreeProjection() async throws {
        let root = try makeTemporaryRoot("inspect-database-mounts")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let mount = try XcircuiteDesignDatabaseMount(
            mountID: XcircuiteDatabaseMountID(rawValue: "target"),
            alias: XcircuiteDatabaseMountAlias(rawValue: "design"),
            providerProfileID: XcircuiteDatabaseProviderProfileID(
                rawValue: "managed-local"
            ),
            availabilityReference: XcircuiteDesignDatabaseAvailabilityReference(
                namespace: "workspace",
                segments: ["databases", "target"]
            ),
            expectedDatabaseID: try DesignDatabaseID(high: 900, low: 1),
            requestedAuthorization: DesignDatabaseAuthorizationGrantSet([
                .read,
                .proposeCandidate,
            ]),
            requiredFeatureCapabilities: [],
            necessity: .required,
            cachePolicy: .providerOnly
        )
        _ = try await store.upsertDatabaseMount(mount)

        let output = try await XcircuiteFlowCLICommand.run(arguments: [
            "inspect-database-mounts",
            "--project-root",
            root.path(percentEncoded: false),
            "--pretty",
        ])
        let inspection = try JSONDecoder().decode(
            XcircuiteDatabaseMountInspection.self,
            from: Data(output.utf8)
        )

        #expect(
            inspection.schemaVersion
                == XcircuiteDatabaseMountInspection.currentSchemaVersion
        )
        #expect(
            inspection.projectManifestSchemaVersion
                == XcircuiteProjectManifest.currentSchemaVersion
        )
        #expect(inspection.mounts == [mount])
        #expect(inspection.projectIdentity.displayName == root.lastPathComponent)

        var object = try #require(
            JSONSerialization.jsonObject(with: Data(output.utf8))
                as? [String: Any]
        )
        object["schemaVersion"] = 2
        let unsupported = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(
                XcircuiteDatabaseMountInspection.self,
                from: unsupported
            )
        }
    }

    @Test func inspectDatabaseMountsRejectsAnUninitializedWorkspace() async throws {
        let root = try makeTemporaryRoot("inspect-database-mounts-missing")
        defer { removeTemporaryRoot(root) }

        do {
            _ = try await XcircuiteFlowCLICommand.run(arguments: [
                "inspect-database-mounts",
                "--project-root",
                root.path(percentEncoded: false),
            ])
            Issue.record("An uninitialized workspace was inspected as valid.")
        } catch XcircuiteFlowCLIError.readFailed(let reason) {
            #expect(reason.contains("canonical project manifest"))
        } catch {
            Issue.record("Unexpected mount inspection error: \(error)")
        }
    }

    @Test func evaluateRunGuardReportsMissingEvidence() async throws {
        let root = try makeTemporaryRoot("missing-evidence")
        defer { removeTemporaryRoot(root) }
        let runID = "run-xcircuite-agent-loop"
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.ensureWorkspace()
        try await prepareTestRun(runID: runID, store: store)
        try await store.appendRunAction(
            FlowRunActionRecord(
                actionID: "action-1",
                runID: runID,
                actor: FlowRunActor(kind: .agent, identifier: "external-agent"),
                actionKind: "layout.edit",
                status: .succeeded
            ),
        )
        let profile = FlowAgentLoopProfile(
            profileID: "xcircuite-loop-profile",
            requiredEvidence: [
                FlowAgentLoopProfile.RequiredEvidence(
                    evidenceID: "required-drc",
                    artifactRole: "drc-summary"
                ),
            ]
        )
        let profileURL = root.appending(path: "agent-loop-profile.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(profile).write(to: profileURL, options: .atomic)

        let output = try await XcircuiteFlowCLICommand.run(arguments: [
            "evaluate-run-guard",
            "--project-root",
            root.path(percentEncoded: false),
            "--run-id",
            runID,
            "--profile",
            profileURL.path(percentEncoded: false),
        ])
        let data = try #require(output.data(using: .utf8))
        let result = try JSONDecoder().decode(FlowRunGuardEvaluationResult.self, from: data)

        #expect(result.verdict.status == .needsHumanReview)
        #expect(result.verdict.triggeredDetectors.contains { $0.detectorID == "missingRequiredEvidence" })
    }

    @Test func compareArtifactsPersistsEvaluation() async throws {
        let root = try makeTemporaryRoot("compare-artifacts")
        defer { removeTemporaryRoot(root) }
        let runID = "run-xcircuite-compare-artifacts"
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.ensureWorkspace()
        try await prepareTestRun(runID: runID, store: store)
        try await writeSimulationSummaryEnvelope(root: root, runID: runID)

        let output = try await XcircuiteFlowCLICommand.run(arguments: [
            "compare-artifacts",
            "--project-root",
            root.path(percentEncoded: false),
            "--run-id",
            runID,
            "--pretty",
        ])
        let data = try #require(output.data(using: .utf8))
        let result = try JSONDecoder().decode(FlowRunCrossArtifactEvaluationResult.self, from: data)

        #expect(result.evaluation.status == .accepted)
        let evaluationReference = try #require(result.artifactReferences.first)
        let ledger = try await store.loadRunLedger(runID: runID)
        let evaluationArtifact = try #require(ledger.artifacts.first {
            $0.logicalID == "cross-artifact-evaluation"
                && $0.reference == evaluationReference
        })
        #expect(evaluationArtifact.path.hasPrefix(
            ".xcircuite/runs/\(runID)/reports/cross-artifact-evaluation-sha256-"
        ))
        #expect(evaluationArtifact.path.hasSuffix(".json"))
        #expect(fileExists(evaluationArtifact.path, in: root))
        let retainedContent = try await store.loadArtifactContent(for: evaluationArtifact)
        let retainedEvaluation = try JSONDecoder().decode(
            FlowCrossArtifactEvaluation.self,
            from: retainedContent
        )
        #expect(retainedEvaluation == result.evaluation)
    }

    @Test func writeOpAmpEvaluationProfileProducesDeveloperUsableProfile() async throws {
        let root = try makeTemporaryRoot("opamp-profile")
        defer { removeTemporaryRoot(root) }
        let profileURL = root.appending(path: "profiles/opamp-evaluation-profile.json")

        let output = try await XcircuiteFlowCLICommand.run(arguments: [
            "write-opamp-evaluation-profile",
            "--out",
            profileURL.path(percentEncoded: false),
            "--profile-id",
            "opamp-profile-test",
            "--pretty",
        ])
        let outputData = try #require(output.data(using: .utf8))
        let outputProfile = try JSONDecoder().decode(FlowEvaluationProfile.self, from: outputData)
        let fileProfile = try JSONDecoder().decode(
            FlowEvaluationProfile.self,
            from: Data(contentsOf: profileURL)
        )

        #expect(outputProfile.profileID == "opamp-profile-test")
        #expect(fileProfile.metricChannels.contains { $0.channelID == "ac.dcGain" })
        #expect(fileProfile.requiredAnalyses.contains { $0.analysisID == "dc-operating-point" })
        #expect(fileProfile.artifactRoles.contains { $0.role == "simulation-summary" && $0.required })
    }

    private func writeSimulationSummaryEnvelope(root: URL, runID: String) async throws {
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let summaryPath = ".xcircuite/runs/\(runID)/evidence/simulation-summary.json"
        let summaryURL = root.appending(path: summaryPath)
        try FileManager.default.createDirectory(
            at: summaryURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(#"{"status":"accepted"}"#.utf8).write(to: summaryURL, options: .atomic)
        let binding = try await store.makeArtifactBinding(
            forProjectRelativePath: summaryPath,
            logicalID: "simulation-summary",
            kind: .report,
            format: .json
        )
        let envelope = FlowArtifactEnvelope(
            artifactID: "simulation-summary",
            role: "simulation-summary",
            binding: binding,
            evaluationResult: FlowEvaluationResult(
                evaluationID: "simulation-evaluation",
                specID: "opamp-spec",
                status: .accepted,
                channelResults: [
                    FlowEvaluationChannelResult(
                        channelID: "gain",
                        status: .accepted,
                        observedValue: .scalar(60)
                    ),
                ],
                summary: "Simulation summary accepted."
            )
        )
        _ = try await persistTestArtifactEnvelope(envelope, runID: runID, store: store)
    }

    private func makeTemporaryRoot(_ name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "XcircuiteAgentLoopCLITests-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func removeTemporaryRoot(_ root: URL) {
        let path = root.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else {
            return
        }
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove temporary root: \(error)")
        }
    }

    private func fileExists(_ relativePath: String, in root: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(
            atPath: root.appending(path: relativePath).path(percentEncoded: false),
            isDirectory: &isDirectory
        ) && !isDirectory.boolValue
    }
}
