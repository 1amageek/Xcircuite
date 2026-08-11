import DesignDatabaseCore
import Xcircuite

public struct XcircuiteFlowCLIDatabaseRetentionRequest:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let retention: DesignRevisionRetentionRequest

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        retention: DesignRevisionRetentionRequest
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
        self.retention = retention
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
        case retention
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database retention schema version \(Self.currentSchemaVersion)."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        retention = try container.decode(
            DesignRevisionRetentionRequest.self,
            forKey: .retention
        )
    }
}
