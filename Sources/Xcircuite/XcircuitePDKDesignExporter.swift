import DesignDatabaseCore
import PDKDesignDatabaseRuntimeAdapter

public struct XcircuitePDKDesignExporter:
    XcircuiteDesignExporting,
    Sendable
{
    public let exporterKey = "pdk.canonical-json"
    public let documentSchemaID = "lsi.pdk-design-database-export.v1"

    public init() {}

    public func export(
        snapshot: any DesignReadSnapshot,
        budget: XcircuiteDesignExportBudget
    ) async throws -> XcircuiteDesignExportProduct {
        let state = try await PDKDesignDatabaseSnapshotReader().readProcess(
            from: snapshot,
            budget: try PDKDatabaseReadBudget(
                maximumPageCount: budget.maximumPageCount,
                pageFetchLimit: budget.pageFetchLimit
            )
        )
        return try XcircuiteCanonicalDesignExportEncoder.makeProduct(
            exporterKey: exporterKey,
            documentSchemaID: documentSchemaID,
            snapshot: snapshot,
            state: state == nil ? .absent : .present,
            payload: state
        )
    }
}
