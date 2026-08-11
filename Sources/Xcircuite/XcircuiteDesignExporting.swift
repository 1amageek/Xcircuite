import DesignDatabaseCore

public protocol XcircuiteDesignExporting: Sendable {
    var exporterKey: String { get }
    var documentSchemaID: String { get }

    func export(
        snapshot: any DesignReadSnapshot,
        budget: XcircuiteDesignExportBudget
    ) async throws -> XcircuiteDesignExportProduct
}
