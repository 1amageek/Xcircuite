import PDKDesignDatabaseSchema

public struct XcircuiteLayoutStageImportContext: Sendable, Hashable, Codable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let pdk: PDKDatabaseProcessState
    public let sourcePDK: PDKDatabaseFacetSourceBinding
    public let documentLogicalID: String
    public let sourceArtifactLogicalID: String
    public let metadata: [String: String]

    public init(
        pdk: PDKDatabaseProcessState,
        sourcePDK: PDKDatabaseFacetSourceBinding,
        documentLogicalID: String = "layout-document",
        sourceArtifactLogicalID: String,
        metadata: [String: String] = [:]
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.pdk = pdk
        self.sourcePDK = sourcePDK
        self.documentLogicalID = documentLogicalID
        self.sourceArtifactLogicalID = sourceArtifactLogicalID
        self.metadata = metadata
    }
}
