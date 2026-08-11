import CircuiteFoundation
import DesignFlowKernel
import ReleaseCore

public struct XcircuiteFlowCLIReleaseInspectionOutput:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let runID: String
    public let bundleArtifact: FlowArtifactBinding
    public let bundle: ReleaseExactBundle
    public let verifiedContentIdentities: [ArtifactID]

    public init(
        runID: String,
        bundleArtifact: FlowArtifactBinding,
        bundle: ReleaseExactBundle,
        verifiedContentIdentities: [ArtifactID]
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.runID = runID
        self.bundleArtifact = bundleArtifact
        self.bundle = bundle
        self.verifiedContentIdentities = verifiedContentIdentities.sorted {
            $0.description < $1.description
        }
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case runID
        case bundleArtifact
        case bundle
        case verifiedContentIdentities
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected release inspection output schema version \(Self.currentSchemaVersion)."
            )
        }
        runID = try container.decode(String.self, forKey: .runID)
        bundleArtifact = try container.decode(
            FlowArtifactBinding.self,
            forKey: .bundleArtifact
        )
        bundle = try container.decode(
            ReleaseExactBundle.self,
            forKey: .bundle
        )
        verifiedContentIdentities = try container.decode(
            [ArtifactID].self,
            forKey: .verifiedContentIdentities
        )
    }
}
