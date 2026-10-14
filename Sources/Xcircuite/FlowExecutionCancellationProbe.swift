import Foundation
import DesignFlowKernel
import SignoffToolSupport
import Synchronization

/// Durable cancellation is observed by an independently owned, bounded monitor.
struct FlowExecutionCancellationProbe {
    static let defaultReadTimeoutSeconds: Double = 1
    static let defaultMaximumLedgerByteCount: UInt64 = 16 * 1_024 * 1_024
    static let defaultMaximumControlByteCount: UInt64 = 64 * 1_024

    static func withControl<Result: Sendable>(
        context: FlowExecutionContext,
        cleanupTimeoutSeconds: Double = 2,
        processExecutablePath: String? = nil,
        operation: @Sendable (TimedProcessControl) async throws -> Result
    ) async throws -> Result {
        guard let owner = context.infrastructure as? any XcircuitePendingProcessCleanupRetaining else {
            throw XcircuiteWorkspaceStoreError.writeFailed("Flow process execution requires a cleanup lifetime owner.")
        }
        return try await withControl(runID: context.runID, projectRoot: context.xcircuiteProjectRoot(),
            cleanupOwner: owner, cleanupTimeoutSeconds: cleanupTimeoutSeconds,
            processExecutablePath: processExecutablePath, operation: operation)
    }

    static func withControl<Result: Sendable>(
        runID: String,
        projectRoot: URL,
        cleanupOwner owner: any XcircuitePendingProcessCleanupRetaining,
        cleanupTimeoutSeconds: Double,
        processExecutablePath: String? = nil,
        operation: @Sendable (TimedProcessControl) async throws -> Result
    ) async throws -> Result {
        let reservation = try await owner.reservePendingProcessCleanupSlot()
        do {
            let result = try await withControl(runID: runID,
                projectRoot: projectRoot, processExecutablePath: processExecutablePath, operation: operation)
            await owner.releasePendingProcessCleanupSlot(reservation)
            return result
        } catch {
            if let processError = error as? TimedProcessError,
               case .executionFailed(let failure) = processError, failure.cleanupHandle != nil {
                do { try await closeCleanup(after: processError, timeoutSeconds: cleanupTimeoutSeconds) }
                catch {
                    try await owner.retainPendingProcessCleanup(failure, reservation: reservation)
                    throw XcircuitePendingProcessCleanupError(failures: [failure])
                }
            }
            await owner.releasePendingProcessCleanupSlot(reservation)
            throw error
        }
    }

    static func withControl<Result: Sendable>(
        runID: String,
        projectRoot: URL,
        readTimeoutSeconds: Double = defaultReadTimeoutSeconds,
        maximumLedgerByteCount: UInt64 = defaultMaximumLedgerByteCount,
        maximumControlByteCount: UInt64 = defaultMaximumControlByteCount,
        processExecutablePath: String? = nil,
        operation: @Sendable (TimedProcessControl) async throws -> Result
    ) async throws -> Result {
        let store = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        let control = TimedProcessControl()
        let requestedCancellation = Mutex<FlowRunCancellationRequest?>(nil)
        let read: @Sendable () async throws -> Bool = {
            let request = try await store.loadBoundedCancellationRequest(runID: runID,
                timeoutSeconds: readTimeoutSeconds, maximumLedgerByteCount: maximumLedgerByteCount,
                maximumControlByteCount: maximumControlByteCount)
            if let request { requestedCancellation.withLock { $0 = request } }
            return request != nil
        }
        // Admit the canonical control projection before spawning a child.
        if try await read() { control.requestCancellation() }
        let monitor = Task {
            do {
                while !Task.isCancelled, control.request == nil {
                    try await Task.sleep(for: .milliseconds(100))
                    if try await read() { control.requestCancellation() }
                }
            } catch {
                if !Task.isCancelled { control.requestFailure(reason: String(describing: error)) }
            }
        }
        let outcome: Swift.Result<Result, any Error>
        do { outcome = .success(try await operation(control)) }
        catch { outcome = .failure(error) }
        monitor.cancel()
        await monitor.value
        // Typed process evidence and lifetime ownership precede cancellation normalization.
        if case .failure(let error) = outcome,
           let processError = error as? TimedProcessError,
           case .executionFailed = processError {
            throw processError
        }
        if case .success(let value) = outcome, let processResult = value as? TimedProcessResult {
            let cause: TimedProcessFailureCause?
            switch control.request {
            case .cancelled: cause = .cancelled
            case .failed(let reason): cause = .controlFailed(reason)
            case nil: cause = nil
            }
            if let cause {
                throw TimedProcessError.executionFailed(TimedProcessFailure(
                    executablePath: processExecutablePath ?? "<flow-process>", cause: cause,
                    standardOutputData: processResult.standardOutputData,
                    standardErrorData: processResult.standardErrorData))
            }
        }
        switch control.request {
        case .cancelled:
            if let request = requestedCancellation.withLock({ $0 }) {
                throw FlowRunCancellationError.requested(request)
            }
            throw XcircuiteWorkspaceStoreError.readFailed("Verified cancellation request was not retained by the monitor.")
        case .failed(let reason): throw XcircuiteWorkspaceStoreError.readFailed(reason)
        case nil: return try outcome.get()
        }
    }

    static func cancellationCheck(control: TimedProcessControl) -> @Sendable () async throws -> Bool {
        {
            switch control.request {
            case .cancelled: return true
            case .failed(let reason): throw XcircuiteWorkspaceStoreError.readFailed(reason)
            case nil: return false
            }
        }
    }

    /// A failed close propagates the original failure and its explicit cleanup owner.
    static func closeCleanup(after error: TimedProcessError, timeoutSeconds: Double) async throws {
        guard case .executionFailed(let failure) = error, let handle = failure.cleanupHandle else { return }
        do { try await handle.close(timeoutSeconds: timeoutSeconds) }
        catch { throw TimedProcessError.executionFailed(failure) }
    }
}
