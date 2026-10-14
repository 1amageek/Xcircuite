import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import ReleaseCore
import Testing
@testable import Xcircuite
import XcircuiteFlowCLISupport

@Suite("Exact release bundle artifacts")
struct XcircuiteReleaseExactBundleStoreTests {
    @Test("validated exact release bundle remains separately readable")
    func persistsExactReleaseBundle() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "exact-release-bundle-run"
        _ = try await prepareTestRun(runID: runID, store: store)
        let bundle = try makeBundle()

        let artifact = try await XcircuiteReleaseExactBundleStore(
            workspaceStore: store
        ).persist(bundle, runID: runID)

        let retained = try await store.readJSON(
            ReleaseExactBundle.self,
            from: artifact
        )
        #expect(retained == bundle)
        let ledger = try await store.loadAttestedRunLedger(runID: runID)
        #expect(ledger.artifacts.contains(artifact))
        #expect(ledger.actions.last?.actionKind == "release.retainExactBundle")
        #expect(ledger.actions.last?.outputs == [artifact.reference])
    }

    @Test("invalid release bundle is rejected before artifact publication")
    func rejectsInvalidBundleBeforePersistence() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let invalid = ReleaseExactBundle(
            rootRevision: DesignRevisionReference(
                databaseID: try DesignDatabaseID(high: 101, low: 1),
                revisionID: DesignRevisionID(high: 101, low: 2)
            ),
            databaseRevisions: [],
            semanticDependencyGraphDigest: try digest("1"),
            contentIdentities: [],
            approvalContentIdentities: [],
            qualificationContentIdentities: [],
            retentionReceipts: []
        )

        await #expect(
            throws: XcircuiteReleaseExactBundleStoreError.self
        ) {
            _ = try await XcircuiteReleaseExactBundleStore(
                workspaceStore: store
            ).persist(invalid, runID: "invalid-release-bundle-run")
        }
        #expect(!(try await store.workspaceItemExists(at: ".xcircuite/runs")))
    }

    @Test("CLI verifies a retained exact release bundle and every content identity")
    func inspectsRetainedExactReleaseBundle() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "inspect-exact-release-bundle-run"
        _ = try await prepareTestRun(runID: runID, store: store)
        let approval = try await persistEvidence(
            "approval",
            runID: runID,
            store: store
        )
        let qualification = try await persistEvidence(
            "qualification",
            runID: runID,
            store: store
        )
        let verification = try await persistEvidence(
            "verification",
            runID: runID,
            store: store
        )
        let bundle = try makeBundle(
            approval: approval.reference.id,
            qualification: qualification.reference.id,
            verification: verification.reference.id
        )
        let bundleArtifact = try await XcircuiteReleaseExactBundleStore(
            workspaceStore: store
        ).persist(bundle, runID: runID)
        let releaseLedger = try await store.loadAttestedRunLedger(runID: runID)
        #expect(
            Set(releaseLedger.actions.last?.inputs ?? []) == Set([
                approval.reference,
                qualification.reference,
                verification.reference,
            ])
        )
        let requestURL = root.appending(path: "release-inspection-request.json")
        try JSONEncoder().encode(
            XcircuiteFlowCLIReleaseInspectionRequest(
                runID: runID,
                bundleArtifact: bundleArtifact
            )
        ).write(to: requestURL, options: .atomic)

        let json = try await XcircuiteFlowCLICommand.run(arguments: [
            "inspect-release-bundle",
            "--project-root",
            root.path(percentEncoded: false),
            "--request",
            requestURL.path(percentEncoded: false),
        ])
        let output = try JSONDecoder().decode(
            XcircuiteFlowCLIReleaseInspectionOutput.self,
            from: Data(json.utf8)
        )

        #expect(
            output.schemaVersion
                == XcircuiteFlowCLIReleaseInspectionOutput.currentSchemaVersion
        )
        #expect(output.runID == runID)
        #expect(output.bundleArtifact == bundleArtifact)
        #expect(output.bundle == bundle)
        #expect(
            output.verifiedContentIdentities.map(\.description)
                == bundle.contentIdentities.map(\.description).sorted()
        )
    }

    @Test("CLI rejects a bundle whose content identity is not retained by the run")
    func rejectsUnretainedReleaseContentIdentity() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "reject-unretained-release-content-run"
        _ = try await prepareTestRun(runID: runID, store: store)
        let approval = try await persistEvidence(
            "approval",
            runID: runID,
            store: store
        )
        let qualification = try await persistEvidence(
            "qualification",
            runID: runID,
            store: store
        )
        let unretainedVerification = try artifactID("unretained-verification")
        let bundle = try makeBundle(
            approval: approval.reference.id,
            qualification: qualification.reference.id,
            verification: unretainedVerification
        )
        let bundleArtifact = try await XcircuiteReleaseExactBundleStore(
            workspaceStore: store
        ).persist(bundle, runID: runID)
        let requestURL = root.appending(path: "release-inspection-request.json")
        try JSONEncoder().encode(
            XcircuiteFlowCLIReleaseInspectionRequest(
                runID: runID,
                bundleArtifact: bundleArtifact
            )
        ).write(to: requestURL, options: .atomic)

        do {
            _ = try await XcircuiteFlowCLICommand.run(arguments: [
                "inspect-release-bundle",
                "--project-root",
                root.path(percentEncoded: false),
                "--request",
                requestURL.path(percentEncoded: false),
            ])
            Issue.record("Unretained release content was inspected as valid.")
        } catch XcircuiteFlowCLIError.releaseInspectionFailed(let reason) {
            #expect(reason.contains(unretainedVerification.description))
        } catch {
            Issue.record("Unexpected release inspection error: \(error)")
        }
    }

    private func makeBundle() throws -> ReleaseExactBundle {
        try makeBundle(
            approval: artifactID("approval"),
            qualification: artifactID("qualification"),
            verification: artifactID("verification")
        )
    }

    private func makeBundle(
        approval: ArtifactID,
        qualification: ArtifactID,
        verification: ArtifactID
    ) throws -> ReleaseExactBundle {
        let databaseID = try DesignDatabaseID(high: 101, low: 1)
        let revision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 101, low: 2)
        )
        let operation = DesignDatabaseOperationReference(
            databaseID: databaseID,
            authorizationSubjectScopeID: try DesignAuthorizationSubjectScopeID(
                high: 101,
                low: 3
            ),
            operationID: try DesignDatabaseOperationID(
                rawValue: "retain-exact-release-bundle"
            )
        )
        return ReleaseExactBundle(
            rootRevision: revision,
            databaseRevisions: [
                ReleaseDatabaseRevisionBinding(
                    databaseRole: "design",
                    revision: revision
                ),
            ],
            semanticDependencyGraphDigest: try digest("2"),
            contentIdentities: [approval, qualification, verification],
            approvalContentIdentities: [approval],
            qualificationContentIdentities: [qualification],
            retentionReceipts: [
                DesignRevisionRetentionReceipt(
                    operation: operation,
                    claimID: try DesignRevisionRetentionID(
                        rawValue: "exact-release-bundle"
                    ),
                    revision: revision,
                    generation: 1,
                    reachabilityGeneration: 1,
                    state: .active,
                    outcomeDigest: try digest("3")
                ),
            ]
        )
    }

    private func persistEvidence(
        _ logicalID: String,
        runID: String,
        store: XcircuiteWorkspaceStore
    ) async throws -> FlowArtifactBinding {
        try await store.persistArtifact(
            content: Data(logicalID.utf8),
            logicalID: logicalID,
            relativePath: try ArtifactRelativePath(segments: [
                XcircuiteWorkspaceLayout.directoryName,
                "runs",
                runID,
                "release-evidence",
                "\(logicalID).json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            ),
            runID: runID,
            producer: nil,
            mode: .immutable
        )
    }

    private func artifactID(_ value: String) throws -> ArtifactID {
        let data = Data(value.utf8)
        return try ArtifactReference(
            digest: SHA256ContentDigester().digest(data: data),
            byteCount: UInt64(data.count),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            )
        ).id
    }

    private func digest(_ character: Character) throws -> ContentDigest {
        try ContentDigest(
            algorithm: .sha256,
            hexadecimalValue: String(repeating: character, count: 64)
        )
    }

    private func makeTemporaryRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString,
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        return root
    }

    private func remove(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            Issue.record(
                "Failed to clean up exact release bundle fixture: \(error.localizedDescription)"
            )
        }
    }
}
