import Foundation

#if os(Linux)
import Glibc
#else
import Darwin
#endif

/// Cross-process advisory lock for mutations inside one `.xcircuite` workspace.
///
/// Actor isolation orders calls made through one store instance. The file lock
/// additionally orders independent store instances and separate processes.
struct XcircuiteWorkspaceFileLock: Sendable {
    static func withExclusiveLock<T>(
        at lockURL: URL,
        _ operation: () throws -> T
    ) throws -> T {
        let descriptor = open(lockURL.path(percentEncoded: false), O_CREAT | O_RDWR, 0o600)
        guard descriptor >= 0 else {
            throw XcircuiteWorkspaceStoreError.lockFailed(
                String(cString: strerror(errno))
            )
        }
        defer { close(descriptor) }

        guard flock(descriptor, LOCK_EX) == 0 else {
            throw XcircuiteWorkspaceStoreError.lockFailed(
                String(cString: strerror(errno))
            )
        }
        defer { flock(descriptor, LOCK_UN) }
        return try operation()
    }

    /// Local regular-file lock acquisition never waits in a blocking flock call.
    static func withBoundedExclusiveLock<T: Sendable>(
        at lockURL: URL,
        deadline: ContinuousClock.Instant,
        _ operation: @Sendable () throws -> T
    ) async throws -> T {
        let descriptor = open(lockURL.path(percentEncoded: false), O_CREAT | O_RDWR | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else {
            throw XcircuiteWorkspaceStoreError.lockFailed(String(cString: strerror(errno)))
        }
        defer { close(descriptor) }
        var information = stat()
        guard fstat(descriptor, &information) == 0, information.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
            throw XcircuiteWorkspaceStoreError.lockFailed("Workspace lock must be a regular file.")
        }
        while true {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else {
                throw XcircuiteWorkspaceStoreError.lockFailed("Workspace control lock deadline exceeded.")
            }
            if flock(descriptor, LOCK_EX | LOCK_NB) == 0 { break }
            guard errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR else {
                throw XcircuiteWorkspaceStoreError.lockFailed(String(cString: strerror(errno)))
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        defer { flock(descriptor, LOCK_UN) }
        return try operation()
    }

}
