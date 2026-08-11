import DesignDatabaseCore
import Xcircuite

public struct XcircuiteFlowCLIDatabaseMergePublicationRequest:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let submission: DesignDisjointMergePublicationSubmission

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        submission: DesignDisjointMergePublicationSubmission
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
        self.submission = submission
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
        case submission
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database merge publication schema version \(Self.currentSchemaVersion)."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        submission = try container.decode(
            DesignDisjointMergePublicationSubmission.self,
            forKey: .submission
        )
    }
}
