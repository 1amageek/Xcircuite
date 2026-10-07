import Foundation

public enum XcircuiteManagedLocalSQLiteProviderError:
    Error,
    Sendable,
    Equatable,
    LocalizedError
{
    case invalidRootDirectory(String)
    case backingBusy(String)
    case unsafeBacking(String, reason: String)
    case ioFailure(operation: String, path: String, code: Int32)
    case ownedContainerRequired

    public var errorDescription: String? {
        switch self {
        case .backingBusy(let path):
            return "The managed-local backing is busy: \(path)"
        case .unsafeBacking(let path, let reason):
            return "Unsafe managed-local backing \(path): \(reason)"
        case .ioFailure(let operation, let path, let code):
            return "Managed-local \(operation) failed for \(path) (errno \(code))."
        case .ownedContainerRequired:
            return "Managed-local providers require owned container construction to transfer the backing lease."
        case .invalidRootDirectory(let path):
            return "The managed-local SQLite root must be an absolute file URL: \(path)"
        }
    }
}
