import DesignDatabaseCore
import DesignFlowKernel
import Xcircuite

public struct XcircuiteFlowCLICandidatePromotionRequest:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let operationID: DesignDatabaseOperationID
    public let promotionRequest: FlowCandidatePromotionRequest
    public let policyArtifacts: XcircuiteCandidatePromotionPolicyArtifacts

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        operationID: DesignDatabaseOperationID,
        promotionRequest: FlowCandidatePromotionRequest,
        policyArtifacts: XcircuiteCandidatePromotionPolicyArtifacts
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
        self.operationID = operationID
        self.promotionRequest = promotionRequest
        self.policyArtifacts = policyArtifacts
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
        case operationID
        case promotionRequest
        case policyArtifacts
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected candidate promotion request schema version \(Self.currentSchemaVersion)."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        operationID = try container.decode(
            DesignDatabaseOperationID.self,
            forKey: .operationID
        )
        promotionRequest = try container.decode(
            FlowCandidatePromotionRequest.self,
            forKey: .promotionRequest
        )
        policyArtifacts = try container.decode(
            XcircuiteCandidatePromotionPolicyArtifacts.self,
            forKey: .policyArtifacts
        )
    }
}
