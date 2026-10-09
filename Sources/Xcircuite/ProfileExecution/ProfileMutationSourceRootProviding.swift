import Foundation

/// Host authorization to resolve exact local profile sources; never admission evidence.
public protocol ProfileMutationSourceRootProviding: Sendable {
    var profileSourceRoot: URL { get }
}

extension XcircuiteWorkspaceStore: ProfileMutationSourceRootProviding {
    public nonisolated var profileSourceRoot: URL { projectRoot }
}
