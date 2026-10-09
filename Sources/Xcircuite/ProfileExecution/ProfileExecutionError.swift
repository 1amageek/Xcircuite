import Foundation

public enum ProfileExecutionError: Error, Sendable, Equatable {
    case invalidRequest(String)
    case authorityUnavailable
    case exactDatabaseMismatch(String)
    case profileMismatch
    case preparationMismatch(String)
    case unsupportedScope(String)
    case outputMismatch(String)
    case resumeMismatch(String)
    case cleanupFailed(String)
}
