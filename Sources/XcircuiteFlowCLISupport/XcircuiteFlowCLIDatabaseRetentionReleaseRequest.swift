import DesignDatabaseCore
import Xcircuite

public struct XcircuiteFlowCLIDatabaseRetentionReleaseRequest:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let release: DesignRevisionRetentionReleaseRequest

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        release: DesignRevisionRetentionReleaseRequest
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
        self.release = release
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
        case release
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database retention release schema version \(Self.currentSchemaVersion)."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        release = try container.decode(
            DesignRevisionRetentionReleaseRequest.self,
            forKey: .release
        )
    }
}
