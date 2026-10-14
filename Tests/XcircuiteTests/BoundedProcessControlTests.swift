import Foundation
import DesignFlowKernel
import SignoffToolSupport
import Testing
@testable import Xcircuite
#if os(Linux)
import Glibc
#else
import Darwin
#endif

@Suite(.timeLimit(.minutes(1)))
struct BoundedProcessControlTests {
    @Test func configuredProcessBudgetsAreValidatedAndLegacyJSONUsesNamedDefaults() throws {
        var pdk = PDKExternalInspectionProcessConfiguration(executablePath: "/bin/sh")
        let legacyJSON = try JSONEncoder().encode(pdk)
        let decoded = try JSONDecoder().decode(PDKExternalInspectionProcessConfiguration.self, from: legacyJSON)
        #expect(decoded.maximumOutputByteCount == nil)
        #expect(decoded.resolvedMaximumOutputByteCount == PDKExternalInspectionProcessConfiguration.defaultMaximumOutputByteCount)
        pdk.maximumOutputByteCount = 0
        #expect(throws: PDKExternalInspectionProcessConfigurationError.invalidMaximumOutputByteCount(0)) { try pdk.validate() }
        pdk.maximumOutputByteCount = 1
        pdk.cleanupTimeoutSeconds = 0
        #expect(throws: PDKExternalInspectionProcessConfigurationError.invalidCleanupTimeout(0)) { try pdk.validate() }
        var oracle = ElectricalSignoffOracleProcessConfiguration(executablePath: "/bin/sh", arguments: ["{{specPath}}", "{{outputPath}}"])
        oracle.maximumOutputByteCount = 0
        #expect(throws: ElectricalSignoffOracleProcessConfigurationError.invalidMaximumOutputByteCount(0)) { try oracle.validate() }
        oracle.maximumOutputByteCount = 1
        oracle.cleanupTimeoutSeconds = Double.greatestFiniteMagnitude
        #expect(throws: ElectricalSignoffOracleProcessConfigurationError.invalidCleanupTimeout(Double.greatestFiniteMagnitude)) { try oracle.validate() }
    }

    @Test func cleanupAdmissionRejectsCapacityBeforeLaunchAndCanBeReleased() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root, maximumPendingProcessCleanupCount: 1)
        let first = try await store.reservePendingProcessCleanupSlot()
        do {
            _ = try await store.reservePendingProcessCleanupSlot()
            Issue.record("Cleanup admission must reject capacity overflow before launch.")
        } catch let error as XcircuiteWorkspaceStoreError {
            #expect(error.localizedDescription.contains("capacity exhausted"))
        }
        await store.releasePendingProcessCleanupSlot(first)
        let second = try await store.reservePendingProcessCleanupSlot()
        #expect(second != first)
        await store.releasePendingProcessCleanupSlot(second)
    }

    @Test func heldWorkspaceLockFailsWithinReadBudget() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await prepareTestRun(runID: "bounded", store: store)
        let descriptor = try holdWorkspaceLock(root)
        defer { flock(descriptor, LOCK_UN); close(descriptor) }
        let started = ContinuousClock.now
        do {
            _ = try await read(store, timeoutSeconds: 0.05)
            Issue.record("A held workspace lock must fail the bounded read.")
        } catch let error as XcircuiteWorkspaceStoreError {
            #expect(error.localizedDescription.contains("deadline"))
        }
        #expect(started.duration(to: .now) < .seconds(1))
    }

    @Test func oversizedLedgerAndControlAreRejectedBeforeDecode() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await prepareTestRun(runID: "bounded", store: store)
        do {
            _ = try await read(store, maximumLedgerByteCount: 1)
            Issue.record("Oversized ledger must fail.")
        } catch let error as XcircuiteWorkspaceStoreError {
            #expect(error.localizedDescription.contains("byte budget"))
        }
        let request = try FlowRunCancellationRequest(runID: "bounded", requestedBy: "test", reason: "Stop.")
        _ = try await store.persistCancellationRequest(request)
        do {
            _ = try await read(store, maximumControlByteCount: 1)
            Issue.record("Oversized control must fail.")
        } catch let error as XcircuiteWorkspaceStoreError {
            #expect(error.localizedDescription.contains("byte budget"))
        }
        #expect(try await read(store) == request)
    }

    @Test func tamperedControlAndMissingManifestCannotPass() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await prepareTestRun(runID: "bounded", store: store)
        _ = try await store.persistCancellationRequest(
            FlowRunCancellationRequest(runID: "bounded", requestedBy: "test", reason: "Stop."))
        let controlURL = root.appending(path: ".xcircuite/runs/bounded/cancellation.json")
        let original = try String(contentsOf: controlURL, encoding: .utf8)
        try Data(original.replacingOccurrences(of: "Stop.", with: "St0p.").utf8).write(to: controlURL)
        do {
            _ = try await read(store)
            Issue.record("Tampered control must fail.")
        } catch let error as FlowRunLedgerPersistenceError {
            if case .artifactIntegrityFailure = error {} else { Issue.record("Expected control integrity failure.") }
        }
        try FileManager.default.removeItem(at: root.appending(path: ".xcircuite/runs/bounded/manifest.json"))
        do {
            _ = try await read(store)
            Issue.record("Missing canonical manifest must fail.")
        } catch is XcircuiteWorkspaceStoreError {}
    }

    @Test func pendingTransactionIsRejectedWithoutRecovery() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await prepareTestRun(runID: "bounded", store: store)
        let journal = root.appending(path: ".xcircuite/transactions/pending.json")
        try FileManager.default.createDirectory(at: journal.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: journal)
        do {
            _ = try await read(store)
            Issue.record("A pending transaction must stop the control read.")
        } catch let error as XcircuiteWorkspaceStoreError {
            #expect(error.localizedDescription.contains("Pending workspace transaction"))
        }
        #expect(FileManager.default.fileExists(atPath: journal.path))
    }

    @Test func lateControlFailureRetainsCompletedProcessBytes() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await prepareTestRun(runID: "bounded", store: store)
        do {
            _ = try await FlowExecutionCancellationProbe.withControl(runID: "bounded", projectRoot: root,
                processExecutablePath: "/bin/test") { control in
                control.requestFailure(reason: "Control projection failed after child completion.")
                return TimedProcessResult(exitCode: 0, standardOutputData: Data([0xff]), standardErrorData: Data([0xfe]))
            }
            Issue.record("Late control failure must reject process success.")
        } catch let error as TimedProcessError {
            guard case .executionFailed(let failure) = error else { throw error }
            #expect(failure.executablePath == "/bin/test")
            #expect(failure.standardOutputData == Data([0xff]))
            #expect(failure.standardErrorData == Data([0xfe]))
        }
    }

    @Test func monitorFailureStopsRealChildAndRetainsRawOutput() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await prepareTestRun(runID: "bounded", store: store)
        let marker = root.appending(path: "child-started")
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", "printf '\\377'; echo $$; touch '\(marker.path)'; sleep 30"]
        let execution = Task {
            try await FlowExecutionCancellationProbe.withControl(runID: "bounded", projectRoot: root,
                readTimeoutSeconds: 0.1) { control in
                try await TimedProcessRunner(timeoutSeconds: 5, terminationGraceSeconds: 0.1,
                    maximumOutputByteCount: 4_096, cleanupTimeoutSeconds: 1).run(process: process, control: control)
            }
        }
        try await waitForMarker(marker, execution: execution)
        let descriptor = try holdWorkspaceLock(root)
        defer { flock(descriptor, LOCK_UN); close(descriptor) }
        let started = ContinuousClock.now
        do {
            _ = try await execution.value
            Issue.record("Failed monitor must stop the child.")
        } catch let error as TimedProcessError {
            guard case .executionFailed(let failure) = error else { throw error }
            guard case .controlFailed = failure.cause else { throw error }
            #expect(failure.standardOutputData.first == 0xff)
            #expect(failure.cleanupHandle == nil)
            let pidText = String(decoding: failure.standardOutputData.dropFirst(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let childPID = try #require(Int32(pidText))
            #expect(kill(childPID, 0) == -1)
            #expect(errno == ESRCH)
        }
        #expect(started.duration(to: .now) < .seconds(3))
    }

    @Test func durableCancellationStopsRealChildAndReleasesAdmissionSlot() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root, maximumPendingProcessCleanupCount: 1)
        try await prepareTestRun(runID: "bounded", store: store)
        let marker = root.appending(path: "child-started")
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", "echo $$; touch '\(marker.path)'; sleep 30"]
        let execution = Task {
            try await FlowExecutionCancellationProbe.withControl(runID: "bounded", projectRoot: root,
                cleanupOwner: store, cleanupTimeoutSeconds: 1) { control in
                try await TimedProcessRunner(timeoutSeconds: 5, terminationGraceSeconds: 0.1,
                    maximumOutputByteCount: 4_096, cleanupTimeoutSeconds: 1).run(process: process, control: control)
            }
        }
        try await waitForMarker(marker, execution: execution)
        _ = try await store.persistCancellationRequest(
            FlowRunCancellationRequest(runID: "bounded", requestedBy: "test", reason: "Stop child."))
        do {
            _ = try await execution.value
            Issue.record("Durable cancellation must stop the child.")
        } catch let error as TimedProcessError {
            guard case .executionFailed(let failure) = error else { throw error }
            #expect(failure.cause == .cancelled)
            #expect(failure.cleanupHandle == nil)
            let pidText = failure.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            let childPID = try #require(Int32(pidText))
            #expect(kill(childPID, 0) == -1)
            #expect(errno == ESRCH)
        }
        #expect(await store.takePendingProcessCleanupFailures().isEmpty)
        let slot = try await store.reservePendingProcessCleanupSlot()
        await store.releasePendingProcessCleanupSlot(slot)
    }

    private func read(_ store: XcircuiteWorkspaceStore, timeoutSeconds: Double = 1,
        maximumLedgerByteCount: UInt64 = 1_048_576, maximumControlByteCount: UInt64 = 65_536
    ) async throws -> FlowRunCancellationRequest? {
        try await store.loadBoundedCancellationRequest(runID: "bounded", timeoutSeconds: timeoutSeconds,
            maximumLedgerByteCount: maximumLedgerByteCount, maximumControlByteCount: maximumControlByteCount)
    }

    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "bounded-control-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func removeRoot(_ root: URL) {
        do { try FileManager.default.removeItem(at: root) }
        catch { Issue.record("Temporary workspace cleanup failed: \(error)") }
    }

    private func holdWorkspaceLock(_ root: URL) throws -> Int32 {
        let descriptor = open(root.appending(path: ".xcircuite/.workspace.lock").path, O_CREAT | O_RDWR, 0o600)
        guard descriptor >= 0 else { throw XcircuiteWorkspaceStoreError.lockFailed("Test lock open failed.") }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            throw XcircuiteWorkspaceStoreError.lockFailed("Test lock acquisition failed.")
        }
        return descriptor
    }

    private func waitForMarker(_ marker: URL, execution: Task<TimedProcessResult, any Error>) async throws {
        do { try await waitForMarkerFile(marker) }
        catch {
            execution.cancel()
            let outcome = await execution.result
            if case .failure(let failure) = outcome, let processError = failure as? TimedProcessError {
                try await FlowExecutionCancellationProbe.closeCleanup(after: processError, timeoutSeconds: 1)
            }
            throw error
        }
    }

    private func waitForMarkerFile(_ marker: URL) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !FileManager.default.fileExists(atPath: marker.path) {
            guard ContinuousClock.now < deadline else {
                throw XcircuiteWorkspaceStoreError.readFailed("Child did not start within its test budget.")
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
