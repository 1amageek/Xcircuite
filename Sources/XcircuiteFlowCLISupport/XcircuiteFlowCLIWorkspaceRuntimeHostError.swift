import Foundation

public enum XcircuiteFlowCLIWorkspaceRuntimeHostError:
    Error,
    Sendable,
    Equatable,
    LocalizedError
{
    case projectRootMismatch(expected: URL, actual: URL)

    public var errorDescription: String? {
        switch self {
        case .projectRootMismatch(let expected, let actual):
            return "The CLI runtime host is bound to '\(expected.path(percentEncoded: false))', not '\(actual.path(percentEncoded: false))'."
        }
    }
}
