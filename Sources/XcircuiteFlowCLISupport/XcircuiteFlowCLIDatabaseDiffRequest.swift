import DesignDatabaseCore
import Xcircuite

public struct XcircuiteFlowCLIDatabaseDiffRequest:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let diff: DesignRevisionDiffRequest

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        diff: DesignRevisionDiffRequest
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
        self.diff = diff
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
        case diff
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database diff schema version \(Self.currentSchemaVersion)."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        diff = try container.decode(
            DesignRevisionDiffRequest.self,
            forKey: .diff
        )
    }
}
