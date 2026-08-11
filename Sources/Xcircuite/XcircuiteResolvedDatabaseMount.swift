import CircuiteFoundation

public struct XcircuiteResolvedDatabaseMount: Sendable, Equatable {
    public let mountID: XcircuiteDatabaseMountID
    public let alias: XcircuiteDatabaseMountAlias
    public let databaseID: DesignDatabaseID
    public let exactMainRevision: DesignRevisionReference

    public init(
        mountID: XcircuiteDatabaseMountID,
        alias: XcircuiteDatabaseMountAlias,
        databaseID: DesignDatabaseID,
        exactMainRevision: DesignRevisionReference
    ) {
        self.mountID = mountID
        self.alias = alias
        self.databaseID = databaseID
        self.exactMainRevision = exactMainRevision
    }
}
