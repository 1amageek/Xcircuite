import CircuiteFoundation
import DesignFlowKernel
import Foundation
import Testing
@testable import Xcircuite

@Suite("Operation readiness evidence persistence")
struct XcircuiteOperationReadinessEvidenceStoreTests {
    @Test("terminal run retains behavioral evidence as an idempotent action")
    func retainsBehavioralEvidenceWithoutReopeningTerminalRun() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "operation-readiness-evidence-run"
        _ = try await prepareTestRun(runID: runID, store: store)
        let executionEvidence = try await store.persistArtifact(
            content: Data("executed".utf8),
            logicalID: "behavioral-execution",
            relativePath: try ArtifactRelativePath(segments: [
                ".xcircuite",
                "runs",
                runID,
                "reports",
                "behavioral-execution.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .evidence,
                format: .json
            ),
            runID: runID,
            producer: nil,
            mode: .immutable
        )
        try await finalizeTestRun(
            runID: runID,
            stageResults: [
                FlowStageResult(
                    stageID: "behavioral-verification",
                    status: .succeeded
                ),
            ],
            store: store
        )
        let terminal = try await store.loadAttestedRunLedger(runID: runID)
        let registration = XcircuiteOperationRegistration(
            key: XcircuiteOperationKey(
                domainID: "logic",
                operationID: "synthesize"
            ),
            kind: .mutation,
            handlerVersion: "1",
            handlerIdentity: "tests.logic-synthesize"
        )
        let evidence = XcircuiteOperationBehavioralEvidence(
            operationKey: registration.key,
            handlerVersion: registration.handlerVersion,
            handlerIdentity: registration.handlerIdentity,
            suiteID: runID,
            executionID: "planning-to-release",
            outcome: .passed,
            executedAt: terminal.runManifest.finishedAt
                ?? terminal.runManifest.updatedAt,
            executionEvidence: [executionEvidence]
        )
        let evidenceStore = XcircuiteOperationReadinessEvidenceStore(
            workspaceStore: store
        )

        let first = try await evidenceStore.persistBehavioralEvidence(
            evidence,
            runID: runID
        )
        let repeated = try await evidenceStore.persistBehavioralEvidence(
            evidence,
            runID: runID
        )

        #expect(repeated == first)
        #expect(
            try await store.readJSON(
                XcircuiteOperationBehavioralEvidence.self,
                from: first
            ) == evidence
        )
        let retained = try await store.loadAttestedRunLedger(runID: runID)
        #expect(retained.runManifest.status == .succeeded)
        #expect(retained.runManifest.createdAt == terminal.runManifest.createdAt)
        #expect(retained.runManifest.startedAt == terminal.runManifest.startedAt)
        #expect(retained.runManifest.finishedAt == terminal.runManifest.finishedAt)
        #expect(retained.runManifest.revision == terminal.runManifest.revision + 1)
        #expect(retained.artifacts.contains(first))
        #expect(retained.actions.last?.actionKind == "readiness.retainBehavioralEvidence")
        #expect(retained.actions.last?.inputs == [executionEvidence.reference])
        #expect(retained.actions.last?.outputs == [first.reference])
        #expect(
            Set(retained.evidence?.artifacts ?? [])
                == Set(retained.artifacts.map(\.reference))
        )

        let verified = try await XcircuiteOperationReadinessEvidenceVerifier(
            reader: store
        ).verifyBehavioralEvidence(
            first,
            for: registration,
            maximumArtifactByteCount: 1_048_576
        )
        #expect(verified.evidence == evidence)
    }

    @Test("run mismatch is rejected before artifact publication")
    func rejectsRunMismatchBeforePublication() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let evidence = XcircuiteOperationBehavioralEvidence(
            operationKey: XcircuiteOperationKey(
                domainID: "logic",
                operationID: "synthesize"
            ),
            handlerVersion: "1",
            handlerIdentity: "tests.logic-synthesize",
            suiteID: "different-run",
            executionID: "planning-to-release",
            outcome: .passed,
            executedAt: Date(timeIntervalSince1970: 1_700_000_000),
            executionEvidence: []
        )

        await #expect(
            throws: XcircuiteOperationReadinessEvidenceStoreError
                .runIdentifierMismatch(
                    expected: "requested-run",
                    actual: "different-run"
                )
        ) {
            _ = try await XcircuiteOperationReadinessEvidenceStore(
                workspaceStore: store
            ).persistBehavioralEvidence(evidence, runID: "requested-run")
        }
        #expect(!FileManager.default.fileExists(
            atPath: root.appending(path: ".xcircuite").path(percentEncoded: false)
        ))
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

    private func remove(_ root: URL) {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record(
                "Failed to clean up readiness evidence fixture: \(error.localizedDescription)"
            )
        }
    }
}
