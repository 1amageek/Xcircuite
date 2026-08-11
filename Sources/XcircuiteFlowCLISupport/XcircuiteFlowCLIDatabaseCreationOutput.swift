import Xcircuite

public enum XcircuiteFlowCLIDatabaseMountPersistence:
    String,
    Codable,
    Sendable,
    Hashable
{
    case persisted
    case notAttemptedOutcomeUnknown
}

public struct XcircuiteFlowCLIDatabaseCreationOutput:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let execution: XcircuiteDatabaseCreationExecution
    public let mountPersistence: XcircuiteFlowCLIDatabaseMountPersistence

    public init(
        execution: XcircuiteDatabaseCreationExecution,
        mountPersistence: XcircuiteFlowCLIDatabaseMountPersistence
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.execution = execution
        self.mountPersistence = mountPersistence
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case execution
        case mountPersistence
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database creation output schema version \(Self.currentSchemaVersion)."
            )
        }
        execution = try container.decode(
            XcircuiteDatabaseCreationExecution.self,
            forKey: .execution
        )
        mountPersistence = try container.decode(
            XcircuiteFlowCLIDatabaseMountPersistence.self,
            forKey: .mountPersistence
        )
    }
}
