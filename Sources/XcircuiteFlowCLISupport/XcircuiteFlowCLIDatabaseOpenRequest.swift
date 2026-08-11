import Xcircuite

public struct XcircuiteFlowCLIDatabaseOpenRequest:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID

    public init(targetMountID: XcircuiteDatabaseMountID) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database open request schema version \(Self.currentSchemaVersion)."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
    }
}
