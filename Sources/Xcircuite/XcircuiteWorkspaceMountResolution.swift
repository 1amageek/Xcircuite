public enum XcircuiteWorkspaceMountResolution: Sendable, Equatable {
    case mounted(XcircuiteResolvedDatabaseMount)
    case unavailable(
        mountID: XcircuiteDatabaseMountID,
        failure: XcircuiteWorkspaceMountFailure
    )

    public var mountID: XcircuiteDatabaseMountID {
        switch self {
        case .mounted(let mount):
            return mount.mountID
        case .unavailable(let mountID, _):
            return mountID
        }
    }
}
