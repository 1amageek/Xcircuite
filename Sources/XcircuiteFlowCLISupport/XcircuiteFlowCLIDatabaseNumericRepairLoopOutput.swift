import DesignFlowKernel
import Xcircuite

public struct XcircuiteFlowCLIDatabaseNumericRepairLoopOutput:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let record: XcircuiteDatabaseNumericRepairLoopRecord
    public let recordArtifact: FlowArtifactBinding

    public init(result: XcircuiteDatabaseNumericRepairLoopResult) {
        schemaVersion = Self.currentSchemaVersion
        record = result.record
        recordArtifact = result.recordArtifact
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case record
        case recordArtifact
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database numeric repair loop output schema version \(Self.currentSchemaVersion)."
            )
        }
        record = try container.decode(
            XcircuiteDatabaseNumericRepairLoopRecord.self,
            forKey: .record
        )
        recordArtifact = try container.decode(
            FlowArtifactBinding.self,
            forKey: .recordArtifact
        )
    }
}
