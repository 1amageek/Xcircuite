import DesignDatabaseCore
import StandardCellLibraryDesignDatabaseRuntimeAdapter

public struct XcircuiteStandardCellLibraryDesignExporter:
    XcircuiteDesignExporting,
    Sendable
{
    public let exporterKey = "standard-cell-library.canonical-json"
    public let documentSchemaID =
        "lsi.standard-cell-library-design-database-export.v1"

    public init() {}

    public func export(
        snapshot: any DesignReadSnapshot,
        budget: XcircuiteDesignExportBudget
    ) async throws -> XcircuiteDesignExportProduct {
        let state = try await StandardCellLibraryDesignDatabaseSnapshotReader()
            .readState(
                from: snapshot,
                budget: try StandardCellLibraryReadBudget(
                    maximumPageCount: budget.maximumPageCount,
                    pageFetchLimit: budget.pageFetchLimit
                )
            )
        let exportState: XcircuiteDesignExportState
        if state.invalidation != nil {
            exportState = .invalidated
        } else {
            exportState = state.library == nil ? .absent : .present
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
