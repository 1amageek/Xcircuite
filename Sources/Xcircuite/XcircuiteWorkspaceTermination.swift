public enum XcircuiteWorkspaceTermination: Sendable, Equatable {
    case closed
    case alreadyClosed
    case cleanupFailed([XcircuiteWorkspaceProviderCleanupFailure])
}
