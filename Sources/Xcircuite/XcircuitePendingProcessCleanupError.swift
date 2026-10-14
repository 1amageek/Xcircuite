import Foundation
import SignoffToolSupport

/// The receiver owns these failures and must close or transfer their cleanup handles.
public struct XcircuitePendingProcessCleanupError: Error, Sendable, LocalizedError {
    public let failures: [TimedProcessFailure]
    public let secondaryIssues: [String]

    public init(failures: [TimedProcessFailure], secondaryIssues: [String] = []) {
        self.failures = failures
        self.secondaryIssues = secondaryIssues
    }

    public var errorDescription: String? {
        (["External process cleanup remains pending for \(failures.count) process group(s)."] + secondaryIssues)
            .joined(separator: " ")
    }
}
