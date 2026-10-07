import Darwin
import DesignDatabaseCore
import DesignDatabaseRuntime
import Foundation

/// Owns a permanent sidecar lock and its directory capabilities.
actor XcircuiteManagedLocalSQLiteBackingLease {
    enum Mode: Sendable { case shared, exclusive }
    private struct Identity: Sendable, Equatable {
        let device: dev_t
        let inode: ino_t
        init(_ info: stat) { device = info.st_dev; inode = info.st_ino }
    }

    nonisolated let databaseURL: URL
    private let rootURL: URL
    private let parentDescriptor: Int32
    private let databaseName: String
    private let lockName: String
    private let rootIdentity: Identity
    private let parentIdentity: Identity
    private let lockIdentity: Identity
    private let originalDatabaseIdentity: Identity?
    private enum RetirementState {
        case live([Int32])
        case retired(DesignDatabaseRuntimeError?)
    }
    private var retirementState: RetirementState
    private let retireDescriptor: @Sendable (Int32) -> Int32

    init(rootDirectory: URL, locator: DesignDatabaseLocator, databaseURL: URL, mode: Mode,
         retireDescriptor: @escaping @Sendable (Int32) -> Int32 = { Darwin.close($0) })
        throws(XcircuiteManagedLocalSQLiteProviderError)
    {
        self.databaseURL = databaseURL
        self.retireDescriptor = retireDescriptor
        rootURL = rootDirectory
        guard let basename = locator.segments.last else { throw .invalidRootDirectory(rootDirectory.path) }
        databaseName = basename + ".sqlite"
        lockName = databaseName + ".authority.lock"
        var descriptors: [Int32] = []
        do {
            try FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
            let rootFD = Darwin.open(rootDirectory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            guard rootFD >= 0 else { throw Self.ioFailure("open root", path: rootDirectory.path) }
            descriptors.append(rootFD)
            let rootStat = try Self.info(rootFD, path: rootDirectory.path)
            var parentFD = rootFD
            for segment in [locator.namespace] + locator.segments.dropLast() {
                if mkdirat(parentFD, segment, 0o700) != 0 && errno != EEXIST {
                    throw Self.ioFailure("create managed directory", path: segment)
                }
                let nextFD = openat(parentFD, segment, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard nextFD >= 0 else { throw Self.ioFailure("open managed directory without symlinks", path: segment) }
                if parentFD != rootFD {
                    let retired = descriptors.removeLast()
                    descriptors.append(nextFD)
                    guard Darwin.close(retired) == 0 else { throw Self.ioFailure("close directory", path: segment) }
                } else {
                    descriptors.append(nextFD)
                }
                parentFD = nextFD
            }
            let parentStat = try Self.info(parentFD, path: databaseURL.deletingLastPathComponent().path)
            let lockFD = openat(parentFD, lockName, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard lockFD >= 0 else { throw Self.ioFailure("open permanent authority sidecar", path: lockName) }
            descriptors.append(lockFD)
            let lockStat = try Self.info(lockFD, path: lockName)
            try Self.requireSingleRegularFile(lockStat, path: lockName)
            let operation = (mode == .shared ? LOCK_SH : LOCK_EX) | LOCK_NB
            guard flock(lockFD, operation) == 0 else {
                if errno == EWOULDBLOCK || errno == EAGAIN { throw XcircuiteManagedLocalSQLiteProviderError.backingBusy(databaseURL.path) }
                throw Self.ioFailure("acquire backing authority", path: lockName)
            }
            let databaseStat = try Self.fileInfo(parentFD, name: databaseName)
            if let databaseStat { try Self.requireSingleRegularFile(databaseStat, path: databaseURL.path) }
            parentDescriptor = parentFD
            rootIdentity = Identity(rootStat)
            parentIdentity = Identity(parentStat)
            lockIdentity = Identity(lockStat)
            originalDatabaseIdentity = databaseStat.map(Identity.init)
            retirementState = .live(descriptors)
        } catch {
            let primary = error
            var cleanupErrors: [Int32] = []
            for descriptor in descriptors.reversed() {
                if Darwin.close(descriptor) != 0 { cleanupErrors.append(errno) }
            }
            if !cleanupErrors.isEmpty { throw .unsafeBacking(databaseURL.path, reason: "Admission failed: \(primary); descriptor cleanup failed: \(cleanupErrors)") }
            if let typed = primary as? XcircuiteManagedLocalSQLiteProviderError { throw typed }
            throw .unsafeBacking(databaseURL.path, reason: String(describing: primary))
        }
    }

    /// Used only before the resource is published; the local construction scope owns release.
    func validateBacking(databaseMustExist: Bool = false) throws(XcircuiteManagedLocalSQLiteProviderError) {
        var rootStat = stat()
        var parentStat = stat()
        guard fstatat(AT_FDCWD, rootURL.path, &rootStat, 0) == 0,
              fstatat(AT_FDCWD, databaseURL.deletingLastPathComponent().path, &parentStat, 0) == 0,
              Identity(rootStat) == rootIdentity, Identity(parentStat) == parentIdentity,
              let lockStat = try Self.fileInfo(parentDescriptor, name: lockName),
              Identity(lockStat) == lockIdentity else {
            throw .unsafeBacking(databaseURL.path, reason: "Managed directory or sidecar identity changed during container construction.")
        }
        try Self.requireSingleRegularFile(lockStat, path: lockName)
        if let databaseStat = try Self.fileInfo(parentDescriptor, name: databaseName) {
            try Self.requireSingleRegularFile(databaseStat, path: databaseURL.path)
            if let originalDatabaseIdentity, Identity(databaseStat) != originalDatabaseIdentity {
                throw .unsafeBacking(databaseURL.path, reason: "The SQLite backing identity changed during container construction.")
            }
        } else if databaseMustExist || originalDatabaseIdentity != nil {
            throw .unsafeBacking(databaseURL.path, reason: "The SQLite backing disappeared during container construction.")
        }
    }

    func release() throws(DesignDatabaseRuntimeError) {
        let descriptors: [Int32]
        switch retirementState {
        case .retired(let failure):
            if let failure { throw failure }
            return
        case .live(let owned):
            descriptors = owned
        }
        var failures: [Int32] = []
        // No suspension permits another release to finish before this retirement completes.
        // Closing the sidecar releases flock. Retired descriptors are never retried or reused.
        for descriptor in descriptors.reversed() {
            if retireDescriptor(descriptor) != 0 { failures.append(errno) }
        }
        if !failures.isEmpty {
            let failure = DesignDatabaseRuntimeError.containerProviderFailed(reason: "Managed backing lease cleanup failed: \(failures)")
            retirementState = .retired(failure)
            throw failure
        }
        retirementState = .retired(nil)
    }

    isolated deinit {
        // Explicit release reports failures. This is the last-resort cleanup of an abandoned owner.
        if case .live(let descriptors) = retirementState {
            for descriptor in descriptors.reversed() { _ = Darwin.close(descriptor) }
        }
    }

    private static func info(_ descriptor: Int32, path: String) throws(XcircuiteManagedLocalSQLiteProviderError) -> stat {
        var value = stat()
        guard fstat(descriptor, &value) == 0 else { throw ioFailure("inspect descriptor", path: path) }
        return value
    }

    private static func fileInfo(_ parent: Int32, name: String) throws(XcircuiteManagedLocalSQLiteProviderError) -> stat? {
        var value = stat()
        guard fstatat(parent, name, &value, AT_SYMLINK_NOFOLLOW) == 0 else {
            if errno == ENOENT { return nil }
            throw ioFailure("inspect managed file", path: name)
        }
        return value
    }

    private static func requireSingleRegularFile(_ info: stat, path: String) throws(XcircuiteManagedLocalSQLiteProviderError) {
        guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else {
            throw .unsafeBacking(path, reason: "Managed database and sidecar files must be regular files with one hard link.")
        }
    }

    private static func ioFailure(_ operation: String, path: String) -> XcircuiteManagedLocalSQLiteProviderError {
        .ioFailure(operation: operation, path: path, code: errno)
    }
}
