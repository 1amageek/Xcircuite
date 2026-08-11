import DesignFlowKernel
import Foundation

public struct XcircuiteOperationBehavioralEvidence:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public enum Outcome: String, Codable, Sendable, Hashable {
        case passed
        case failed
    }

    public let schemaVersion: Int
    public let operationKey: XcircuiteOperationKey
    public let handlerVersion: String
    public let handlerIdentity: String
    public let suiteID: String
    public let executionID: String
    public let outcome: Outcome
    public let executedAt: Date
    public let executionEvidence: [FlowArtifactBinding]

    public init(
        operationKey: XcircuiteOperationKey,
        handlerVersion: String,
        handlerIdentity: String,
        suiteID: String,
        executionID: String,
        outcome: Outcome,
        executedAt: Date,
        executionEvidence: [FlowArtifactBinding]
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.operationKey = operationKey
        self.handlerVersion = handlerVersion
        self.handlerIdentity = handlerIdentity
        self.suiteID = suiteID
        self.executionID = executionID
        self.outcome = outcome
        self.executedAt = executedAt
        self.executionEvidence = executionEvidence
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case operationKey
        case handlerVersion
        case handlerIdentity
        case suiteID
        case executionID
        case outcome
        case executedAt
        case executionEvidence
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Unsupported operation behavioral evidence schema version \(schemaVersion)."
            )
        }
        self.schemaVersion = schemaVersion
        operationKey = try container.decode(
            XcircuiteOperationKey.self,
            forKey: .operationKey
        )
        handlerVersion = try container.decode(String.self, forKey: .handlerVersion)
        handlerIdentity = try container.decode(String.self, forKey: .handlerIdentity)
        suiteID = try container.decode(String.self, forKey: .suiteID)
        executionID = try container.decode(String.self, forKey: .executionID)
        outcome = try container.decode(Outcome.self, forKey: .outcome)
        executedAt = try container.decode(Date.self, forKey: .executedAt)
        executionEvidence = try container.decode(
            [FlowArtifactBinding].self,
            forKey: .executionEvidence
        )
    }
}
