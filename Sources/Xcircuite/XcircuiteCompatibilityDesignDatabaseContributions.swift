import DesignDatabaseRuntime
import OpenDBDesignDatabaseRuntimeAdapter

enum XcircuiteCompatibilityDesignDatabaseContributions {
    static func make()
        throws(DesignDatabaseRuntimeError) -> [DesignDatabaseRuntimeContribution] {
        do {
            return [
                try OpenDBDesignDatabaseRuntimeAdapter().contribution(),
            ]
        } catch let error as DesignDatabaseRuntimeError {
            throw error
        } catch {
            throw .frameworkConfigurationFailed(reason: String(describing: error))
        }
    }
}
