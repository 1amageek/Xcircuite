import DesignDatabaseCore
import Xcircuite

public struct XcircuiteFlowCLIDatabaseMergeAssessmentOutput:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let assessment: DesignDisjointMergeAssessment

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        assessment: DesignDisjointMergeAssessment
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
        self.assessment = assessment
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
        case assessment
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database merge assessment output schema version \(Self.currentSchemaVersion)."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        assessment = try container.decode(
            DesignDisjointMergeAssessment.self,
            forKey: .assessment
        )
    }
}
