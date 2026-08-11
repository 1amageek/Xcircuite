import DesignDatabaseCore
import Xcircuite

public struct XcircuiteFlowCLIDatabaseMergeAssessmentRequest:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let merge: DesignDisjointMergeRequest

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        merge: DesignDisjointMergeRequest
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
        self.merge = merge
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
        case merge
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database merge assessment schema version \(Self.currentSchemaVersion)."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        merge = try container.decode(
            DesignDisjointMergeRequest.self,
            forKey: .merge
        )
    }
}
