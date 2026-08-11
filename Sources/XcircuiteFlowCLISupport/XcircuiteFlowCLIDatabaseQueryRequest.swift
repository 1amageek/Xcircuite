import CircuiteFoundation
import DesignDatabaseCore
import Xcircuite

public struct XcircuiteFlowCLIDatabaseQueryRequest:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let revision: DesignRevisionReference
    public let query: DesignQueryRequest

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        revision: DesignRevisionReference,
        query: DesignQueryRequest
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
        self.revision = revision
        self.query = query
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
        case revision
        case query
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database query schema version \(Self.currentSchemaVersion)."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        revision = try container.decode(
            DesignRevisionReference.self,
            forKey: .revision
        )
        query = try container.decode(
            DesignQueryRequest.self,
            forKey: .query
        )
    }
}
