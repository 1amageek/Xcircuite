import Foundation
import CircuiteFoundation
import CircuiteFoundationCrypto
import CircuiteFoundationFoundation
import DesignFlowKernel
#if os(Linux)
import Glibc
#else
import Darwin
#endif

extension XcircuiteWorkspaceStore {
    /// Local filesystem control reads reject pending transactions instead of recovering them.
    nonisolated func loadBoundedCancellationRequest(
        runID: String,
        timeoutSeconds: Double,
        maximumLedgerByteCount: UInt64,
        maximumControlByteCount: UInt64
    ) async throws -> FlowRunCancellationRequest? {
        try FlowIdentifierValidator().validate(runID, kind: .runID)
        let timeoutNanoseconds = (timeoutSeconds * 1_000_000_000).rounded()
        guard timeoutSeconds.isFinite, timeoutSeconds > 0,
              timeoutNanoseconds.isFinite, timeoutNanoseconds >= 0, timeoutNanoseconds < Double(UInt64.max),
              maximumLedgerByteCount > 0, maximumLedgerByteCount < UInt64(Int.max),
              maximumControlByteCount > 0, maximumControlByteCount < UInt64(Int.max) else {
            throw XcircuiteWorkspaceStoreError.readFailed("Invalid bounded cancellation read budgets.")
        }
        let deadline = ContinuousClock.now.advanced(by: .nanoseconds(UInt64(timeoutNanoseconds)))
        let lockURL = workspaceRoot.appending(path: ".workspace.lock")
        guard ProjectPathBoundary().contains(lockURL, projectRoot: projectRoot) else {
            throw XcircuiteWorkspaceStoreError.pathOutsideWorkspace(lockURL.path)
        }
        return try await XcircuiteWorkspaceFileLock.withBoundedExclusiveLock(at: lockURL, deadline: deadline) {
            try Self.rejectPendingControlTransactions(projectRoot: projectRoot, deadline: deadline)
            let prefix = ".xcircuite/runs/\(runID)"
            let ledgerData = try Self.readBoundedControlFile(projectRoot: projectRoot,
                path: "\(prefix)/ledger.json", maximumByteCount: maximumLedgerByteCount, deadline: deadline)
            let manifestData = try Self.readBoundedControlFile(projectRoot: projectRoot,
                path: "\(prefix)/manifest.json", maximumByteCount: maximumLedgerByteCount, deadline: deadline)
            let ledger = try JSONDecoder().decode(FlowRunLedger.self, from: ledgerData)
            let manifest = try JSONDecoder().decode(FlowRunManifest.self, from: manifestData)
            try Self.validateLedgerProjection(ledger, requestedRunID: runID, manifest: manifest)
            try Self.checkControlReadDeadline(deadline)
            let path = "\(prefix)/cancellation.json"
            let bindings = ledger.artifacts.filter { $0.path == path }
            guard !bindings.isEmpty else {
                guard ledger.cancellationRequest == nil else {
                    throw XcircuiteWorkspaceStoreError.decodeFailed("Cancellation request has no retained control binding.")
                }
                return nil
            }
            guard bindings.count == 1, let binding = bindings.first,
                  try binding.requireLocalRootID() == artifactRootID,
                  try binding.requireLocalRelativePath().stringValue == path else {
                throw XcircuiteWorkspaceStoreError.decodeFailed("Cancellation control binding is not unique and local.")
            }
            let content = try Self.readBoundedControlFile(projectRoot: projectRoot, path: path,
                maximumByteCount: maximumControlByteCount, deadline: deadline)
            guard UInt64(content.count) == binding.reference.byteCount,
                  try SHA256ContentDigester().digest(data: content) == binding.reference.digest else {
                throw FlowRunLedgerPersistenceError.artifactIntegrityFailure(path: path, reason: "Control byte count or digest mismatch.")
            }
            let request = try JSONDecoder().decode(FlowRunCancellationRequest.self, from: content)
            guard request.runID == runID, ledger.cancellationRequest == request else {
                throw XcircuiteWorkspaceStoreError.decodeFailed("Cancellation control and canonical ledger differ.")
            }
            try Self.checkControlReadDeadline(deadline)
            return request
        }
    }

    private nonisolated static func checkControlReadDeadline(_ deadline: ContinuousClock.Instant) throws {
        try Task.checkCancellation()
        guard ContinuousClock.now < deadline else {
            throw XcircuiteWorkspaceStoreError.readFailed("Cancellation control read deadline exceeded.")
        }
    }

    private nonisolated static func rejectPendingControlTransactions(
        projectRoot: URL, deadline: ContinuousClock.Instant
    ) throws {
        try checkControlReadDeadline(deadline)
        let url = projectRoot.appending(path: ".xcircuite/transactions")
        guard ProjectPathBoundary().contains(url, projectRoot: projectRoot) else {
            throw XcircuiteWorkspaceStoreError.pathOutsideWorkspace(url.path)
        }
        guard let directory = opendir(url.path(percentEncoded: false)) else {
            if errno == ENOENT { return }
            throw XcircuiteWorkspaceStoreError.readFailed(String(cString: strerror(errno)))
        }
        defer { closedir(directory) }
        var count = 0
        while true {
            try checkControlReadDeadline(deadline)
            errno = 0
            guard let entry = readdir(directory) else {
                guard errno == 0 else { throw XcircuiteWorkspaceStoreError.readFailed(String(cString: strerror(errno))) }
                return
            }
            count += 1
            guard count <= 1_024 else {
                throw XcircuiteWorkspaceStoreError.readFailed("Transaction directory exceeds bounded control inspection limit.")
            }
            let name = withUnsafePointer(to: entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout.size(ofValue: entry.pointee.d_name)) { String(cString: $0) }
            }
            if !name.hasPrefix("."), name.hasSuffix(".json") {
                throw XcircuiteWorkspaceStoreError.readFailed("Pending workspace transaction requires recovery before control inspection.")
            }
        }
    }

    private nonisolated static func readBoundedControlFile(
        projectRoot: URL, path: String, maximumByteCount: UInt64, deadline: ContinuousClock.Instant
    ) throws -> Data {
        try checkControlReadDeadline(deadline)
        let url = projectRoot.appending(path: path)
        guard ProjectPathBoundary().contains(url, projectRoot: projectRoot) else {
            throw XcircuiteWorkspaceStoreError.pathOutsideWorkspace(path)
        }
        let descriptor = open(url.path(percentEncoded: false), O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            throw XcircuiteWorkspaceStoreError.readFailed(String(cString: strerror(errno)))
        }
        defer { close(descriptor) }
        var information = stat()
        guard fstat(descriptor, &information) == 0,
              information.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG), information.st_size >= 0,
              UInt64(information.st_size) <= maximumByteCount else {
            throw XcircuiteWorkspaceStoreError.readFailed("Control file is not regular or exceeds its byte budget: \(path)")
        }
        var content = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while true {
            try checkControlReadDeadline(deadline)
            // Read at most limit + 1 even if a concurrent writer grows the same inode.
            let capacity = min(buffer.count, Int(maximumByteCount) - content.count + 1)
            let byteCount = buffer.withUnsafeMutableBytes { bytes in
                #if os(Linux)
                return Glibc.read(descriptor, bytes.baseAddress, capacity)
                #else
                return Darwin.read(descriptor, bytes.baseAddress, capacity)
                #endif
            }
            if byteCount == 0 { break }
            if byteCount < 0 {
                if errno == EINTR { continue }
                throw XcircuiteWorkspaceStoreError.readFailed(String(cString: strerror(errno)))
            }
            guard UInt64(content.count) + UInt64(byteCount) <= maximumByteCount else {
                throw XcircuiteWorkspaceStoreError.readFailed("Control file grew beyond its byte budget: \(path)")
            }
            content.append(buffer, count: byteCount)
        }
        try checkControlReadDeadline(deadline)
        return content
    }
}
