import Foundation
import CircuiteFoundation
import CircuiteFoundationFileSystem
import CircuiteFoundationFoundation
import DesignFlowKernel
import SignoffToolSupport
import Synchronization

/// Concrete persistence boundary for the project-local `.xcircuite` directory.
///
/// The store owns filesystem access only. Flow lifecycle and run semantics remain
/// in DesignFlowKernel and are injected through its persistence protocols.
public actor XcircuiteWorkspaceStore {
    public nonisolated let projectRoot: URL
    public nonisolated let workspaceRoot: URL
    public nonisolated let artifactRootID: ArtifactRootID

    let pathBoundary = ProjectPathBoundary()
    let fileManager = FileManager.default
    let transactionFault: XcircuiteWorkspaceTransactionFault?
    nonisolated let pendingProcessCleanupState: Mutex<XcircuitePendingProcessCleanupState>

    public init(projectRoot: URL, maximumPendingProcessCleanupCount: Int = 32) throws {
        guard maximumPendingProcessCleanupCount > 0 else {
            throw XcircuiteWorkspaceStoreError.writeFailed("Process cleanup capacity must be positive.")
        }
        guard projectRoot.isFileURL, projectRoot.path(percentEncoded: false).hasPrefix("/") else {
            throw XcircuiteWorkspaceStoreError.projectRootIsNotAbsolute
        }

        let normalizedRoot = projectRoot.standardizedFileURL
        var isDirectory: ObjCBool = false
        if fileManager.fileExists(atPath: normalizedRoot.path(percentEncoded: false), isDirectory: &isDirectory), !isDirectory.boolValue {
            throw XcircuiteWorkspaceStoreError.projectRootIsNotDirectory
        }

        self.projectRoot = normalizedRoot
        self.workspaceRoot = normalizedRoot.appending(path: ".xcircuite", directoryHint: .isDirectory)
        self.artifactRootID = Self.workspaceArtifactRootID
        self.transactionFault = nil
        self.pendingProcessCleanupState = Mutex(.init(maximumCount: maximumPendingProcessCleanupCount))
    }

    init(
        projectRoot: URL,
        transactionFault: XcircuiteWorkspaceTransactionFault
    ) throws {
        guard projectRoot.isFileURL, projectRoot.path(percentEncoded: false).hasPrefix("/") else {
            throw XcircuiteWorkspaceStoreError.projectRootIsNotAbsolute
        }

        let normalizedRoot = projectRoot.standardizedFileURL
        var isDirectory: ObjCBool = false
        if fileManager.fileExists(atPath: normalizedRoot.path(percentEncoded: false), isDirectory: &isDirectory), !isDirectory.boolValue {
            throw XcircuiteWorkspaceStoreError.projectRootIsNotDirectory
        }

        self.projectRoot = normalizedRoot
        self.workspaceRoot = normalizedRoot.appending(path: ".xcircuite", directoryHint: .isDirectory)
        self.artifactRootID = Self.workspaceArtifactRootID
        self.transactionFault = transactionFault
        self.pendingProcessCleanupState = Mutex(.init(maximumCount: 32))
    }

    public func ensureWorkspace() throws {
        do {
            try fileManager.createDirectory(at: workspaceRoot, withIntermediateDirectories: true)
            try rejectSymbolicWorkspaceRoot()
        } catch {
            if let error = error as? XcircuiteWorkspaceStoreError {
                throw error
            }
            throw XcircuiteWorkspaceStoreError.writeFailed(error.localizedDescription)
        }
    }

    /// Completes any durable workspace transaction interrupted before its commit marker was removed.
    public func recoverPendingTransactions() throws {
        try ensureWorkspace()
        let lockURL = workspaceRoot.appending(path: ".workspace.lock")
        try XcircuiteWorkspaceFileLock.withExclusiveLock(at: lockURL) {
            try transactionCoordinator.recoverPendingTransactions()
        }
    }

    var transactionCoordinator: XcircuiteWorkspaceTransactionCoordinator {
        XcircuiteWorkspaceTransactionCoordinator(
            projectRoot: projectRoot,
            workspaceRoot: workspaceRoot,
            fileManager: fileManager
        )
    }

    public func url(for relativePath: String) throws -> URL {
        let workspaceRelativePath = try workspaceRelativePath(fromProjectRelativePath: relativePath)
        let url = try validatedWorkspaceURL(for: workspaceRelativePath)
        guard pathBoundary.contains(url, projectRoot: workspaceRoot) else {
            throw XcircuiteWorkspaceStoreError.pathOutsideWorkspace(relativePath)
        }
        return url
    }

    public func write(_ data: Data, to relativePath: String) throws {
        try write(data, to: relativePath, immutable: false)
    }

    /// Persists an immutable artifact.
    ///
    /// Repeating an identical write is idempotent. Replacing existing bytes is
    /// rejected so a retained run artifact can never be silently rewritten.
    public func writeImmutable(_ data: Data, to relativePath: String) throws {
        try write(data, to: relativePath, immutable: true)
    }

    private func write(_ data: Data, to relativePath: String, immutable: Bool) throws {
        try ensureWorkspace()
        let destination = try url(for: relativePath)
        let parent = destination.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
            _ = try url(for: relativePath)
            let lockURL = workspaceRoot.appending(path: ".workspace.lock")
            try XcircuiteWorkspaceFileLock.withExclusiveLock(at: lockURL) {
                try transactionCoordinator.recoverPendingTransactions()
                if immutable, fileManager.fileExists(atPath: destination.path(percentEncoded: false)) {
                    let existing = try Data(contentsOf: destination, options: [.mappedIfSafe])
                    guard existing == data else {
                        throw XcircuiteWorkspaceStoreError.immutableArtifactConflict(relativePath)
                    }
                    return
                }
                try data.write(to: destination, options: [.atomic])
            }
        } catch let error as XcircuiteWorkspaceStoreError {
            throw error
        } catch {
            throw XcircuiteWorkspaceStoreError.writeFailed(error.localizedDescription)
        }
    }

    public func read(from relativePath: String) throws -> Data {
        try ensureWorkspace()
        let source = try url(for: relativePath)
        do {
            let lockURL = workspaceRoot.appending(path: ".workspace.lock")
            return try XcircuiteWorkspaceFileLock.withExclusiveLock(at: lockURL) {
                try transactionCoordinator.recoverPendingTransactions()
                guard fileManager.fileExists(atPath: source.path(percentEncoded: false)) else {
                    throw XcircuiteWorkspaceStoreError.missingArtifact(relativePath)
                }
                return try Data(contentsOf: source, options: [.mappedIfSafe])
            }
        } catch let error as XcircuiteWorkspaceStoreError {
            throw error
        } catch {
            throw XcircuiteWorkspaceStoreError.readFailed(error.localizedDescription)
        }
    }

    /// Atomically validates and replaces mutable workspace state while holding
    /// the workspace's cross-process writer lock.
    func replace(
        _ data: Data,
        at relativePath: String,
        validatingCurrent validation: @Sendable (Data?) throws -> Void
    ) throws {
        try ensureWorkspace()
        let destination = try url(for: relativePath)
        let parent = destination.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
            _ = try url(for: relativePath)
            let lockURL = workspaceRoot.appending(path: ".workspace.lock")
            try XcircuiteWorkspaceFileLock.withExclusiveLock(at: lockURL) {
                try transactionCoordinator.recoverPendingTransactions()
                let current: Data?
                if fileManager.fileExists(atPath: destination.path(percentEncoded: false)) {
                    current = try Data(contentsOf: destination, options: [.mappedIfSafe])
                } else {
                    current = nil
                }
                try validation(current)
                try data.write(to: destination, options: [.atomic])
            }
        } catch let error as XcircuiteWorkspaceStoreError {
            throw error
        } catch {
            throw error
        }
    }

    @discardableResult
    public func verify(_ binding: FlowArtifactBinding) async throws -> ArtifactIntegrity {
        _ = try await loadArtifactContent(for: binding)
        return ArtifactIntegrity()
    }

    /// Reads and decodes JSON through an exact identity-to-availability binding.
    public func readJSON<Value: Decodable & Sendable>(
        _ type: Value.Type,
        from binding: FlowArtifactBinding
    ) async throws -> Value {
        do {
            return try JSONDecoder().decode(type, from: await loadArtifactContent(for: binding))
        } catch let error as XcircuiteWorkspaceStoreError {
            throw error
        } catch {
            throw XcircuiteWorkspaceStoreError.decodeFailed(error.localizedDescription)
        }
    }

    /// Writes an encodable value as sorted-key JSON at a workspace-relative path.
    public func writeJSON<Value: Encodable & Sendable>(_ value: Value, to relativePath: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        do {
            try write(encoder.encode(value), to: relativePath)
        } catch let error as XcircuiteWorkspaceStoreError {
            throw error
        } catch {
            throw XcircuiteWorkspaceStoreError.encodeFailed(error.localizedDescription)
        }
    }

    /// Reads and decodes a value from a workspace-relative JSON path.
    public func readJSON<Value: Decodable & Sendable>(_ type: Value.Type, from relativePath: String) throws -> Value {
        do {
            return try JSONDecoder().decode(type, from: read(from: relativePath))
        } catch let error as XcircuiteWorkspaceStoreError {
            throw error
        } catch {
            throw XcircuiteWorkspaceStoreError.decodeFailed(error.localizedDescription)
        }
    }

    public func writeWorkspaceText(_ text: String, to relativePath: String) throws {
        guard let data = text.data(using: .utf8) else {
            throw XcircuiteWorkspaceStoreError.encodeFailed("Text is not valid UTF-8.")
        }
        try write(data, to: relativePath)
    }

    public func ensureWorkspaceDirectory(at relativePath: String) throws {
        try ensureWorkspace()
        let directory = try url(for: relativePath)
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            _ = try url(for: relativePath)
        } catch let error as XcircuiteWorkspaceStoreError {
            throw error
        } catch {
            throw XcircuiteWorkspaceStoreError.createDirectoryFailed(error.localizedDescription)
        }
    }

    public func workspaceFileExists(at relativePath: String) throws -> Bool {
        let url = try url(for: relativePath)
        var isDirectory: ObjCBool = false
        return fileManager.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isDirectory)
            && !isDirectory.boolValue
    }

    public func workspaceItemExists(at relativePath: String) throws -> Bool {
        fileManager.fileExists(atPath: try url(for: relativePath).path(percentEncoded: false))
    }

    private func validatedWorkspaceURL(for relativePath: String) throws -> URL {
        try rejectSymbolicWorkspaceRoot()
        guard !relativePath.isEmpty,
              !relativePath.hasPrefix("/"),
              !relativePath.contains("\\") else {
            throw XcircuiteWorkspaceStoreError.invalidRelativePath(relativePath)
        }
        let components = relativePath.split(separator: "/", omittingEmptySubsequences: true)
        guard !components.isEmpty, !components.contains(".."), !components.contains(".") else {
            throw XcircuiteWorkspaceStoreError.invalidRelativePath(relativePath)
        }
        return workspaceRoot.appending(path: components.joined(separator: "/"))
    }

    private func rejectSymbolicWorkspaceRoot() throws {
        guard fileManager.fileExists(atPath: workspaceRoot.path(percentEncoded: false)) else {
            return
        }
        do {
            let values = try workspaceRoot.resourceValues(forKeys: [.isSymbolicLinkKey])
            guard values.isSymbolicLink != true else {
                throw XcircuiteWorkspaceStoreError.symbolicWorkspaceRoot(
                    workspaceRoot.path(percentEncoded: false)
                )
            }
        } catch let error as XcircuiteWorkspaceStoreError {
            throw error
        } catch {
            throw XcircuiteWorkspaceStoreError.readFailed(error.localizedDescription)
        }
    }

    static let workspaceArtifactRootID: ArtifactRootID = {
        do {
            return try ArtifactRootID(rawValue: "xcircuite-project")
        } catch {
            preconditionFailure("The static Xcircuite artifact root ID is invalid: \(error)")
        }
    }()

    public func configurationURL(named fileName: String) throws -> URL {
        try XcircuiteWorkspaceLayout(projectRoot: projectRoot).configurationURL(named: fileName)
    }

    public func createWorkspace() throws {
        try ensureWorkspace()
        let manifestURL = XcircuiteWorkspaceLayout(projectRoot: projectRoot).manifestURL
        let lockURL = workspaceRoot.appending(path: ".project.lock")
        try XcircuiteWorkspaceFileLock.withExclusiveLock(at: lockURL) {
            if fileManager.fileExists(atPath: manifestURL.path(percentEncoded: false)) {
                _ = try loadManifest()
                return
            }
            let displayName = projectRoot.lastPathComponent.isEmpty ? "Untitled" : projectRoot.lastPathComponent
            let manifest = XcircuiteProjectManifest.makeDefault(displayName: displayName)
            try writeJSON(
                manifest,
                to: ".xcircuite/\(XcircuiteWorkspaceLayout.manifestFileName)"
            )
        }
    }

    public func isWorkspace() -> Bool {
        var isDirectory: ObjCBool = false
        return fileManager.fileExists(
            atPath: workspaceRoot.path(percentEncoded: false),
            isDirectory: &isDirectory
        ) && isDirectory.boolValue
    }

    public func loadManifest() throws -> XcircuiteProjectManifest {
        try decodeProjectManifest(
            read(
                from: ".xcircuite/\(XcircuiteWorkspaceLayout.manifestFileName)"
            )
        )
    }

    /// Atomically adds or replaces one database mount while preserving every
    /// independently updated project-manifest field.
    @discardableResult
    public func upsertDatabaseMount(
        _ mount: XcircuiteDesignDatabaseMount
    ) throws -> XcircuiteProjectManifest {
        try updateProjectManifest { manifest in
            var mounts = manifest.databaseMounts.filter {
                $0.mountID != mount.mountID
            }
            mounts.append(mount)
            manifest.databaseMounts = mounts.sorted { $0.mountID < $1.mountID }
        }
    }

    /// Atomically removes one database mount.
    @discardableResult
    public func removeDatabaseMount(
        _ mountID: XcircuiteDatabaseMountID
    ) throws -> XcircuiteProjectManifest {
        try updateProjectManifest { manifest in
            guard manifest.databaseMounts.contains(where: {
                $0.mountID == mountID
            }) else {
                throw XcircuiteDatabaseMountManifestError.mountNotFound(mountID)
            }
            manifest.databaseMounts.removeAll { $0.mountID == mountID }
        }
    }

    /// Atomically replaces the mount catalog and canonicalizes its order.
    @discardableResult
    public func replaceDatabaseMounts(
        _ mounts: [XcircuiteDesignDatabaseMount]
    ) throws -> XcircuiteProjectManifest {
        try updateProjectManifest { manifest in
            manifest.databaseMounts = mounts.sorted { $0.mountID < $1.mountID }
        }
    }

    @discardableResult
    func updateProjectManifest(
        _ update: (inout XcircuiteProjectManifest) throws -> Void
    ) throws -> XcircuiteProjectManifest {
        try ensureWorkspace()
        let manifestURL = try url(
            for: ".xcircuite/\(XcircuiteWorkspaceLayout.manifestFileName)"
        )
        let lockURL = workspaceRoot.appending(path: ".workspace.lock")
        return try XcircuiteWorkspaceFileLock.withExclusiveLock(at: lockURL) {
            try transactionCoordinator.recoverPendingTransactions()
            let currentData: Data
            do {
                currentData = try Data(
                    contentsOf: manifestURL,
                    options: [.mappedIfSafe]
                )
            } catch {
                throw XcircuiteWorkspaceStoreError.readFailed(
                    error.localizedDescription
                )
            }
            var manifest = try decodeProjectManifest(currentData)
            try update(&manifest)
            try manifest.validate()

            let encoded: Data
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                encoded = try encoder.encode(manifest)
            } catch let error as XcircuiteDatabaseMountManifestError {
                throw error
            } catch let error as XcircuiteWorkspaceStoreError {
                throw error
            } catch {
                throw XcircuiteWorkspaceStoreError.encodeFailed(
                    error.localizedDescription
                )
            }
            do {
                try encoded.write(to: manifestURL, options: [.atomic])
            } catch {
                throw XcircuiteWorkspaceStoreError.writeFailed(
                    error.localizedDescription
                )
            }
            return manifest
        }
    }

    private func decodeProjectManifest(
        _ data: Data
    ) throws -> XcircuiteProjectManifest {
        do {
            return try JSONDecoder().decode(
                XcircuiteProjectManifest.self,
                from: data
            )
        } catch let error as XcircuiteDatabaseMountManifestError {
            throw error
        } catch let error as XcircuiteWorkspaceStoreError {
            throw error
        } catch {
            if let mountError = Self.databaseMountManifestError(from: error) {
                throw mountError
            }
            throw XcircuiteWorkspaceStoreError.decodeFailed(
                error.localizedDescription
            )
        }
    }

    private static func databaseMountManifestError(
        from error: any Error
    ) -> XcircuiteDatabaseMountManifestError? {
        if let mountError = error as? XcircuiteDatabaseMountManifestError {
            return mountError
        }
        let context: DecodingError.Context
        switch error {
        case DecodingError.dataCorrupted(let value):
            context = value
        case DecodingError.keyNotFound(_, let value):
            context = value
        case DecodingError.typeMismatch(_, let value):
            context = value
        case DecodingError.valueNotFound(_, let value):
            context = value
        default:
            return nil
        }
        guard let underlyingError = context.underlyingError else {
            return nil
        }
        return databaseMountManifestError(from: underlyingError)
    }

    public func makeArtifactBinding(
        forProjectRelativePath path: String,
        logicalID: String? = nil,
        role: ArtifactRole = .output,
        kind: ArtifactKind,
        format: ArtifactFormat
    ) throws -> FlowArtifactBinding {
        try XcircuiteWorkspaceLayout.validateProjectRelativePath(path)
        let relativePath = try ArtifactRelativePath(
            segments: path.split(separator: "/").map(String.init)
        )
        let locator = ArtifactLocator(
            location: try ArtifactLocation(workspaceRelativePath: path),
            role: role,
            kind: kind,
            format: format
        )
        let captured = try LocalArtifactReferencer().reference(
            locator,
            relativeTo: projectRoot
        )
        return try FlowArtifactBinding(
            logicalID: logicalID ?? "project-artifact-\(String(captured.digest.hexadecimalValue.prefix(32)))",
            reference: captured,
            availability: .local(
                artifactID: captured.id,
                rootID: artifactRootID,
                relativePath: relativePath
            )
        )
    }

    public func makeArtifactBinding(
        forProjectRelativePath path: String,
        logicalID: String? = nil,
        kind: ArtifactKind,
        format: ArtifactFormat
    ) throws -> FlowArtifactBinding {
        try makeArtifactBinding(
            forProjectRelativePath: path,
            logicalID: logicalID,
            role: .output,
            kind: kind,
            format: format
        )
    }

    public func writeJSON<Value: Encodable & Sendable>(
        _ value: Value,
        named fileName: String
    ) throws {
        try writeJSON(value, to: ".xcircuite/\(fileName)")
    }

    public func readJSON<Value: Decodable & Sendable>(
        _ type: Value.Type,
        named fileName: String
    ) throws -> Value {
        try readJSON(type, from: ".xcircuite/\(fileName)")
    }

    func workspaceRelativePath(fromProjectRelativePath path: String) throws -> String {
        let prefix = "\(XcircuiteWorkspaceLayout.directoryName)/"
        guard path.hasPrefix(prefix) else {
            throw XcircuiteWorkspaceStoreError.invalidArtifactLocation(path)
        }
        let relativePath = String(path.dropFirst(prefix.count))
        _ = try validatedWorkspaceURL(for: relativePath)
        return relativePath
    }

    func rejectSymbolicWorkspaceRoot(_ root: URL) throws {
        guard fileManager.fileExists(atPath: root.path(percentEncoded: false)) else { return }
        let values = try root.resourceValues(forKeys: [.isSymbolicLinkKey])
        guard values.isSymbolicLink != true else {
            throw XcircuiteWorkspaceStoreError.symbolicWorkspaceRoot(root.path(percentEncoded: false))
        }
    }
}
