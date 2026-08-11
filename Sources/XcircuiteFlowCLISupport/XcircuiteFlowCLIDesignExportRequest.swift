import CircuiteFoundation
import Xcircuite

public struct XcircuiteFlowCLIDesignExportRequest:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let runID: String
    public let targetMountID: XcircuiteDatabaseMountID
    public let revision: DesignRevisionReference
    public let exporterKey: String
    public let budget: XcircuiteDesignExportBudget

    public init(
        runID: String,
        targetMountID: XcircuiteDatabaseMountID,
        revision: DesignRevisionReference,
        exporterKey: String,
        budget: XcircuiteDesignExportBudget
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.runID = runID
        self.targetMountID = targetMountID
        self.revision = revision
        self.exporterKey = exporterKey
        self.budget = budget
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case runID
        case targetMountID
        case revision
        case exporterKey
        case budget
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected design export request schema version \(Self.currentSchemaVersion)."
            )
        }
        runID = try container.decode(String.self, forKey: .runID)
        guard !runID.isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .runID,
                in: container,
                debugDescription: "Design export requires a non-empty run ID."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        revision = try container.decode(
            DesignRevisionReference.self,
            forKey: .revision
        )
        exporterKey = try container.decode(String.self, forKey: .exporterKey)
        guard !exporterKey.isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .exporterKey,
                in: container,
                debugDescription: "Design export requires a non-empty exporter key."
            )
        }
        budget = try container.decode(
            XcircuiteDesignExportBudget.self,
            forKey: .budget
        )
    }
}
