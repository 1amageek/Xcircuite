import Database
import DesignDatabaseRuntime
import LogicDesignDatabaseRuntimeAdapter

public struct XcircuiteDesignDatabaseRegistrationBuilder: Sendable {
    public init() {}

    public func build(actualCellLoader: (any LogicActualCellDatabaseLoading)? = nil)
        throws(DesignDatabaseRuntimeError) -> DesignDatabaseRuntimeRegistrationBundle {
        try DesignDatabaseRuntimeRegistrationBuilder().build(
            schemaVersion: Schema.Version(1, 0, 0),
            contributions:
                XcircuiteCanonicalDesignDatabaseContributions.make(actualCellLoader: actualCellLoader)
                + XcircuiteCompatibilityDesignDatabaseContributions.make()
        )
    }
}
