import CircuiteFoundation
import DesignDatabaseCore
import DesignFlowKernel

public struct XcircuiteDesignExportArtifact:
    Codable,
    Sendable,
    Hashable
{
    public let exporterKey: String
    public let documentSchemaID: String
    public let revision: DesignRevisionReference
    public let state: XcircuiteDesignExportState
    public let artifact: FlowArtifactBinding

    public init(
        exporterKey: String,
        documentSchemaID: String,
        revision: DesignRevisionReference,
        state: XcircuiteDesignExportState,
        artifact: FlowArtifactBinding
    ) {
        self.exporterKey = exporterKey
        self.documentSchemaID = documentSchemaID
        self.revision = revision
        self.state = state
        self.artifact = artifact
    }
}
