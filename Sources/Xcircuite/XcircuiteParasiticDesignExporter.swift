import DesignDatabaseCore
import ParasiticDesignDatabaseRuntimeAdapter

public struct XcircuiteParasiticDesignExporter:
    XcircuiteDesignExporting,
    Sendable
{
    public let exporterKey = "parasitic.canonical-json"
    public let documentSchemaID = "lsi.parasitic-design-database-export.v1"

    public init() {}

    public func export(
        snapshot: any DesignReadSnapshot,
        budget: XcircuiteDesignExportBudget
    ) async throws -> XcircuiteDesignExportProduct {
        let state = try await ParasiticDesignDatabaseSnapshotReader().readState(
            from: snapshot,
            budget: try ParasiticDatabaseReadBudget(
                maximumPageCount: budget.maximumPageCount,
                pageFetchLimit: budget.pageFetchLimit
            )
        )
        let exportState: XcircuiteDesignExportState
        if state.invalidation != nil {
            exportState = .invalidated
        } else {
            exportState = state.parasitics == nil ? .absent : .present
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
