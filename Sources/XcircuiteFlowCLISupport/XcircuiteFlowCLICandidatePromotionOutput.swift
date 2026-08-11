import Xcircuite

public struct XcircuiteFlowCLICandidatePromotionOutput:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let execution: XcircuiteCandidatePromotionExecution

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        execution: XcircuiteCandidatePromotionExecution
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
        self.execution = execution
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
        case execution
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected candidate promotion output schema version \(Self.currentSchemaVersion)."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        execution = try container.decode(
            XcircuiteCandidatePromotionExecution.self,
            forKey: .execution
        )
    }
}
