import Database
import DesignDatabaseRuntime

struct XcircuiteManagedLocalSQLiteOwnedContainer: DesignDatabaseRuntimeOwnedContainer {
    let container: DBContainer
    let lease: XcircuiteManagedLocalSQLiteBackingLease
    func release() async throws(DesignDatabaseRuntimeError) { try await lease.release() }
}
