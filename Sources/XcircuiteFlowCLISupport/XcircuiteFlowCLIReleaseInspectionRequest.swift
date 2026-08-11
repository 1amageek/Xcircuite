import DesignFlowKernel

public struct XcircuiteFlowCLIReleaseInspectionRequest:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let runID: String
    public let bundleArtifact: FlowArtifactBinding

    public init(
        runID: String,
        bundleArtifact: FlowArtifactBinding
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.runID = runID
        self.bundleArtifact = bundleArtifact
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case runID
        case bundleArtifact
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected release inspection schema version \(Self.currentSchemaVersion)."
            )
        }
        runID = try container.decode(String.self, forKey: .runID)
        guard !runID.isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .runID,
                in: container,
                debugDescription: "Release inspection requires a non-empty run ID."
            )
        }
        bundleArtifact = try container.decode(
            FlowArtifactBinding.self,
            forKey: .bundleArtifact
        )
    }
}
