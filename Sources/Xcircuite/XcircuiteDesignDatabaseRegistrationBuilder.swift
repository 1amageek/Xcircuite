import Database
import DesignDatabaseRuntime

public struct XcircuiteDesignDatabaseRegistrationBuilder: Sendable {
    public init() {}

    public func build()
        throws(DesignDatabaseRuntimeError) -> DesignDatabaseRuntimeRegistrationBundle {
        try DesignDatabaseRuntimeRegistrationBuilder().build(
            schemaVersion: Schema.Version(1, 0, 0),
            contributions:
                XcircuiteCanonicalDesignDatabaseContributions.make()
                + XcircuiteCompatibilityDesignDatabaseContributions.make()
        )
    }
}
