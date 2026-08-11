import DesignDatabaseCore
import PhysicalDesignDatabaseRuntimeAdapter

public struct XcircuitePhysicalDesignExporter:
    XcircuiteDesignExporting,
    Sendable
{
    public let exporterKey = "physical.canonical-json"
    public let documentSchemaID = "lsi.physical-design-database-export.v1"

    public init() {}

    public func export(
        snapshot: any DesignReadSnapshot,
        budget: XcircuiteDesignExportBudget
    ) async throws -> XcircuiteDesignExportProduct {
        let state = try await PhysicalDesignDatabaseSnapshotReader().readState(
            from: snapshot,
            budget: try PhysicalDatabaseReadBudget(
                maximumPageCount: budget.maximumPageCount,
                pageFetchLimit: budget.pageFetchLimit
            )
        )
        let exportState: XcircuiteDesignExportState
        if state.invalidation != nil {
            exportState = .invalidated
        } else {
            exportState = state.physical == nil ? .absent : .present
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
