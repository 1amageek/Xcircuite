import DesignDatabaseCore
import LogicDesignDatabaseRuntimeAdapter

public struct XcircuiteLogicDesignExporter:
    XcircuiteDesignExporting,
    Sendable
{
    public let exporterKey = "logic.canonical-json"
    public let documentSchemaID = "lsi.logic-design-database-export.v1"

    public init() {}

    public func export(
        snapshot: any DesignReadSnapshot,
        budget: XcircuiteDesignExportBudget
    ) async throws -> XcircuiteDesignExportProduct {
        let state = try await LogicDesignDatabaseSnapshotReader().readState(
            from: snapshot,
            budget: try LogicDatabaseReadBudget(
                maximumPageCount: budget.maximumPageCount,
                pageFetchLimit: budget.pageFetchLimit
            )
        )
        let exportState: XcircuiteDesignExportState
        if !state.invalidations.isEmpty {
            exportState = .invalidated
        } else if state.rtl == nil,
                  state.gate == nil,
                  state.powerIntent == nil {
            exportState = .absent
        } else {
            exportState = .present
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
