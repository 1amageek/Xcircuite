import Xcircuite

public struct XcircuiteFlowCLIDesignExportOutput:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let runID: String
    public let targetMountID: XcircuiteDatabaseMountID
    public let export: XcircuiteDesignExportArtifact

    public init(
        runID: String,
        targetMountID: XcircuiteDatabaseMountID,
        export: XcircuiteDesignExportArtifact
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.runID = runID
        self.targetMountID = targetMountID
        self.export = export
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case runID
        case targetMountID
        case export
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected design export output schema version \(Self.currentSchemaVersion)."
            )
        }
        runID = try container.decode(String.self, forKey: .runID)
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        export = try container.decode(
            XcircuiteDesignExportArtifact.self,
            forKey: .export
        )
    }
}
