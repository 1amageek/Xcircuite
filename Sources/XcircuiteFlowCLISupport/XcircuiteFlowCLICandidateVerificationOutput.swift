import DesignFlowKernel
import Xcircuite

public struct XcircuiteFlowCLICandidateVerificationOutput:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let dispatchResult: XcircuiteVerificationDispatchResult
    public let evidenceArtifact: FlowArtifactBinding

    public init(
        dispatchResult: XcircuiteVerificationDispatchResult,
        evidenceArtifact: FlowArtifactBinding
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.dispatchResult = dispatchResult
        self.evidenceArtifact = evidenceArtifact
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case dispatchResult
        case evidenceArtifact
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected candidate verification output schema version \(Self.currentSchemaVersion)."
            )
        }
        dispatchResult = try container.decode(
            XcircuiteVerificationDispatchResult.self,
            forKey: .dispatchResult
        )
        evidenceArtifact = try container.decode(
            FlowArtifactBinding.self,
            forKey: .evidenceArtifact
        )
    }
}
