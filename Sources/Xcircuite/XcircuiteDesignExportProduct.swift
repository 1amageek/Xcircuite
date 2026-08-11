import CircuiteFoundation
import DesignDatabaseCore
import Foundation

public struct XcircuiteDesignExportProduct: Sendable, Hashable {
    public let exporterKey: String
    public let documentSchemaID: String
    public let revision: DesignRevisionReference
    public let state: XcircuiteDesignExportState
    public let content: Data

    public init(
        exporterKey: String,
        documentSchemaID: String,
        revision: DesignRevisionReference,
        state: XcircuiteDesignExportState,
        content: Data
    ) {
        self.exporterKey = exporterKey
        self.documentSchemaID = documentSchemaID
        self.revision = revision
        self.state = state
        self.content = content
    }
}
