import CircuitDesignDatabaseRuntimeAdapter
import DesignDatabaseCore

public struct XcircuiteCircuitDesignExporter:
    XcircuiteDesignExporting,
    Sendable
{
    public let exporterKey = "circuit.canonical-json"
    public let documentSchemaID = "lsi.circuit-design-database-export.v1"

    public init() {}

    public func export(
        snapshot: any DesignReadSnapshot,
        budget: XcircuiteDesignExportBudget
    ) async throws -> XcircuiteDesignExportProduct {
        let state = try await CircuitDesignDatabaseSnapshotReader().readCircuit(
            from: snapshot,
            budget: try CircuitDatabaseReadBudget(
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
