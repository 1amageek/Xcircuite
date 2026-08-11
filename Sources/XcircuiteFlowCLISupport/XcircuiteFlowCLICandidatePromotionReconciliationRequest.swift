import DesignFlowKernel
import Xcircuite

public struct XcircuiteFlowCLICandidatePromotionReconciliationRequest:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let priorPromotionArtifact: FlowArtifactBinding
    public let authorizationArtifact: FlowArtifactBinding

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        priorPromotionArtifact: FlowArtifactBinding,
        authorizationArtifact: FlowArtifactBinding
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
        self.priorPromotionArtifact = priorPromotionArtifact
        self.authorizationArtifact = authorizationArtifact
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
        case priorPromotionArtifact
        case authorizationArtifact
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected candidate promotion reconciliation schema version \(Self.currentSchemaVersion)."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        priorPromotionArtifact = try container.decode(
            FlowArtifactBinding.self,
            forKey: .priorPromotionArtifact
        )
        authorizationArtifact = try container.decode(
            FlowArtifactBinding.self,
            forKey: .authorizationArtifact
        )
    }
}
