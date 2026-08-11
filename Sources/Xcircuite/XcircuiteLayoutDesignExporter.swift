import DesignDatabaseCore
import LayoutDesignDatabaseRuntimeAdapter

public struct XcircuiteLayoutDesignExporter:
    XcircuiteDesignExporting,
    Sendable
{
    public let exporterKey = "layout.canonical-json"
    public let documentSchemaID = "lsi.layout-design-database-export.v1"

    public init() {}

    public func export(
        snapshot: any DesignReadSnapshot,
        budget: XcircuiteDesignExportBudget
    ) async throws -> XcircuiteDesignExportProduct {
        let state = try await LayoutDesignDatabaseSnapshotReader().readState(
            from: snapshot,
            budget: try LayoutDatabaseReadBudget(
                maximumPageCount: budget.maximumPageCount,
                pageFetchLimit: budget.pageFetchLimit
            )
        )
        let exportState: XcircuiteDesignExportState
        if state.invalidation != nil {
            exportState = .invalidated
        } else {
            exportState = state.layout == nil ? .absent : .present
        }
        return try XcircuiteCanonicalDesignExportEncoder.makeProduct(
            exporterKey: exporterKey,
            documentSchemaID: documentSchemaID,
            snapshot: snapshot,
            state: exportState,
            payload: state
        )
    }
}
