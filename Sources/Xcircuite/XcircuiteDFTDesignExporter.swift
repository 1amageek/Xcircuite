import DesignDatabaseCore
import DFTDesignDatabaseRuntimeAdapter

public struct XcircuiteDFTDesignExporter:
    XcircuiteDesignExporting,
    Sendable
{
    public let exporterKey = "dft.canonical-json"
    public let documentSchemaID = "lsi.dft-design-database-export.v1"

    public init() {}

    public func export(
        snapshot: any DesignReadSnapshot,
        budget: XcircuiteDesignExportBudget
    ) async throws -> XcircuiteDesignExportProduct {
        let state = try await DFTDesignDatabaseSnapshotReader().readState(
            from: snapshot,
            budget: try DFTDatabaseReadBudget(
                maximumPageCount: budget.maximumPageCount,
                pageFetchLimit: budget.pageFetchLimit
            )
        )
        let exportState: XcircuiteDesignExportState
        if state.invalidation != nil {
            exportState = .invalidated
        } else {
            exportState = state.dft == nil ? .absent : .present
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
