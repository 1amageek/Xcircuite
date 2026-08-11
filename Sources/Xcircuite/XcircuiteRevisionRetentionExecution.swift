import DesignDatabaseCore

public struct XcircuiteRevisionRetentionExecution:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public enum OperationKind: String, Codable, Sendable, Hashable {
        case retain
        case release
    }

    public let schemaVersion: Int
    public let operationKind: OperationKind
    public let initialSubmission: DesignRevisionRetentionSubmission
    public let status: DesignRevisionRetentionStatus
    public let reconciliationCheckCount: UInt32

    public init(
        operationKind: OperationKind,
        initialSubmission: DesignRevisionRetentionSubmission,
        status: DesignRevisionRetentionStatus,
        reconciliationCheckCount: UInt32
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.operationKind = operationKind
        self.initialSubmission = initialSubmission
        self.status = status
        self.reconciliationCheckCount = reconciliationCheckCount
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case operationKind
        case initialSubmission
        case status
        case reconciliationCheckCount
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected revision-retention execution schema version \(Self.currentSchemaVersion)."
            )
        }
        operationKind = try container.decode(
            OperationKind.self,
            forKey: .operationKind
        )
        initialSubmission = try container.decode(
            DesignRevisionRetentionSubmission.self,
            forKey: .initialSubmission
        )
        status = try container.decode(
            DesignRevisionRetentionStatus.self,
            forKey: .status
        )
        reconciliationCheckCount = try container.decode(
            UInt32.self,
            forKey: .reconciliationCheckCount
        )
    }
}
