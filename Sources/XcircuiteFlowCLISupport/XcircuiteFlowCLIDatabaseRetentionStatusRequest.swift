import CircuiteFoundation
import DesignDatabaseCore
import Xcircuite

public struct XcircuiteFlowCLIDatabaseRetentionStatusRequest:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let operation: DesignDatabaseOperationReference
    public let requestDigest: ContentDigest

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
        self.operation = operation
        self.requestDigest = requestDigest
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
        case operation
        case requestDigest
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database retention status schema version \(Self.currentSchemaVersion)."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        operation = try container.decode(
            DesignDatabaseOperationReference.self,
            forKey: .operation
        )
        requestDigest = try container.decode(
            ContentDigest.self,
            forKey: .requestDigest
        )
    }
}
