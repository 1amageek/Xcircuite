import Database
import DesignDatabaseRuntime

/// Constructed only after the exclusive OS backing lease succeeds.
struct XcircuiteManagedLocalSQLiteExclusiveContainer: DesignDatabaseRuntimeExclusiveMaintenanceContainer {
    let owned: XcircuiteManagedLocalSQLiteOwnedContainer
    var container: DBContainer { owned.container }
    func release() async throws(DesignDatabaseRuntimeError) { try await owned.release() }
}
