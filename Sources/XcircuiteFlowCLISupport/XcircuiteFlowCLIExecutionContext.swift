import Xcircuite

public struct XcircuiteFlowCLIExecutionContext: Sendable {
    public let databaseCreator: (any XcircuiteFlowCLIDatabaseCreating)?
    public let databaseHost: (any XcircuiteFlowCLIDatabaseHosting)?
    public let designExportRegistry: XcircuiteDesignExportRegistry?

    public init(
        databaseCreator: (any XcircuiteFlowCLIDatabaseCreating)? = nil,
        databaseHost: (any XcircuiteFlowCLIDatabaseHosting)? = nil,
        designExportRegistry: XcircuiteDesignExportRegistry? = nil
    ) {
        self.databaseCreator = databaseCreator
        self.databaseHost = databaseHost
        self.designExportRegistry = designExportRegistry
    }

    public static let unavailable = Self()
}
