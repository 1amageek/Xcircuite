import DesignDatabaseCore
import Foundation

enum XcircuiteCanonicalDesignExportEncoder {
    static func makeProduct<Payload>(
        exporterKey: String,
        documentSchemaID: String,
        snapshot: any DesignReadSnapshot,
        state: XcircuiteDesignExportState,
        payload: Payload
    ) throws -> XcircuiteDesignExportProduct
    where Payload: Codable & Sendable {
        let document = XcircuiteCanonicalDesignExportDocument(
            exporterKey: exporterKey,
            documentSchemaID: documentSchemaID,
            snapshot: snapshot,
            state: state,
            payload: payload
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return XcircuiteDesignExportProduct(
            exporterKey: exporterKey,
            documentSchemaID: documentSchemaID,
            revision: snapshot.revision,
            state: state,
            content: try encoder.encode(document)
        )
    }
}
