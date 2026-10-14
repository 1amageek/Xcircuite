import Foundation
import Synchronization
import Testing
import DesignFlowKernel
import ToolQualification
import DesignFlowKernel
@testable import Xcircuite

@Suite("Flow execution cancellation probe")
struct FlowExecutionCancellationProbeTests {
    @Test func unreadableCancellationRequestPropagatesError() async throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "xcircuite-cancel-probe-\(UUID().uuidString)")
        defer {
            do {
                try FileManager.default.removeItem(at: root)
            } catch {
                Issue.record("Failed to remove temporary root: \(error)")
            }
        }

        let runID = "run-cancel-probe"
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let runDirectory = try await prepareTestRun(runID: runID, store: store)
        _ = try await store.persistCancellationRequest(
            FlowRunCancellationRequest(
                runID: runID,
                requestedBy: "test",
                reason: "Test corrupted cancellation projection."
            )
        )
        try Data("{".utf8).write(
            to: runDirectory.appending(path: FlowRunProgressStore.cancellationRelativePath),
            options: [.atomic]
        )

        let manifest = try await store.loadManifest()
        let context = FlowExecutionContext(
            workspaceID: try FlowWorkspaceID(rawValue: manifest.identity.projectID),
            runID: runID,
            infrastructure: store,
            toolRegistry: ToolRegistry(),
            healthResults: [:]
        )
        let dispatched = Mutex(false)
        await #expect(throws: FlowRunLedgerPersistenceError.artifactIntegrityFailure(
            path: ".xcircuite/runs/\(runID)/cancellation.json",
            reason: "Control byte count or digest mismatch."
        )) {
            _ = try await FlowExecutionCancellationProbe.withControl(context: context) { _ in
                dispatched.withLock { $0 = true }
                return true
            }
        }
        #expect(!dispatched.withLock { $0 })
    }
}
