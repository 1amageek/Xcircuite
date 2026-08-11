import DesignDatabaseCore
import Xcircuite

public struct XcircuiteFlowCLIDatabaseRetentionStatusOutput:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let status: DesignRevisionRetentionStatus

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        status: DesignRevisionRetentionStatus
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
        self.status = status
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
        case status
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database retention status output schema version \(Self.currentSchemaVersion)."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        status = try container.decode(
            DesignRevisionRetentionStatus.self,
            forKey: .status
        )
    }
}
