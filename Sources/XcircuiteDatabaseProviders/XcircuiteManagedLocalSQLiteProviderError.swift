import Foundation

public enum XcircuiteManagedLocalSQLiteProviderError:
    Error,
    Sendable,
    Equatable,
    LocalizedError
{
    case invalidRootDirectory(String)

    public var errorDescription: String? {
        switch self {
        case .invalidRootDirectory(let path):
            return "The managed-local SQLite root must be an absolute file URL: \(path)"
        }
    }
}
