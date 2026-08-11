import DesignDatabaseCore
import Xcircuite

public struct XcircuiteFlowCLIDatabaseMergePublicationOutput:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let initialResult: DesignDisjointMergePublicationResult
    public let status: DesignDisjointMergePublicationStatus

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        initialResult: DesignDisjointMergePublicationResult,
        status: DesignDisjointMergePublicationStatus
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
        self.initialResult = initialResult
        self.status = status
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
        case initialResult
        case status
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database merge publication output schema version \(Self.currentSchemaVersion)."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        initialResult = try container.decode(
            DesignDisjointMergePublicationResult.self,
            forKey: .initialResult
        )
        status = try container.decode(
            DesignDisjointMergePublicationStatus.self,
            forKey: .status
        )
    }
}
