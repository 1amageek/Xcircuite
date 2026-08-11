import DesignDatabaseCore
import TimingDesignDatabaseRuntimeAdapter

public struct XcircuiteTimingDesignExporter:
    XcircuiteDesignExporting,
    Sendable
{
    public let exporterKey = "timing.canonical-json"
    public let documentSchemaID = "lsi.timing-design-database-export.v1"

    public init() {}

    public func export(
        snapshot: any DesignReadSnapshot,
        budget: XcircuiteDesignExportBudget
    ) async throws -> XcircuiteDesignExportProduct {
        let state = try await TimingDesignDatabaseSnapshotReader().readState(
            from: snapshot,
            budget: try TimingDatabaseReadBudget(
                maximumPageCount: budget.maximumPageCount,
                pageFetchLimit: budget.pageFetchLimit
            )
        )
        let exportState: XcircuiteDesignExportState
        if state.invalidation != nil {
            exportState = .invalidated
        } else {
            exportState = state.timing == nil ? .absent : .present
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
