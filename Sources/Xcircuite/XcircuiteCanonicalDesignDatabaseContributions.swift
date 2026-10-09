import CircuitDesignDatabaseRuntimeAdapter
import DesignDatabaseRuntime
import DFTDesignDatabaseRuntimeAdapter
import LayoutDesignDatabaseRuntimeAdapter
import LogicDesignDatabaseRuntimeAdapter
import ParasiticDesignDatabaseRuntimeAdapter
import PDKDesignDatabaseRuntimeAdapter
import PhysicalDesignDatabaseRuntimeAdapter
import StandardCellLibraryDesignDatabaseRuntimeAdapter
import TimingDesignDatabaseRuntimeAdapter

enum XcircuiteCanonicalDesignDatabaseContributions {
    static func make()
        throws(DesignDatabaseRuntimeError) -> [DesignDatabaseRuntimeContribution] {
        do {
            return [
                try LogicDesignDatabaseRuntimeAdapter().contribution(),
                try PDKDesignDatabaseRuntimeAdapter().contribution(),
                try PDKDatabaseProfileRuntimeAdapter().contribution(),
                try StandardCellLibraryDesignDatabaseRuntimeAdapter().contribution(),
                try CircuitDesignDatabaseRuntimeAdapter().contribution(),
                try LayoutDesignDatabaseRuntimeAdapter().contribution(),
                try PhysicalDesignDatabaseRuntimeAdapter().contribution(),
                try ParasiticDesignDatabaseRuntimeAdapter().contribution(),
                try TimingDesignDatabaseRuntimeAdapter().contribution(),
                try DFTDesignDatabaseRuntimeAdapter().contribution(),
            ]
        } catch let error as DesignDatabaseRuntimeError {
            throw error
        } catch {
            throw .frameworkConfigurationFailed(reason: String(describing: error))
        }
    }
}
