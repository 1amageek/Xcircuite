import CircuiteFoundation

public struct XcircuiteSPICEStructuralTopCellProjectionRecord:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let topCell: String
    public let sourceArtifact: ArtifactReference
    public let projectedArtifact: ArtifactReference

    public init(
        topCell: String,
        sourceArtifact: ArtifactReference,
        projectedArtifact: ArtifactReference
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.topCell = topCell
        self.sourceArtifact = sourceArtifact
        self.projectedArtifact = projectedArtifact
    }
}
