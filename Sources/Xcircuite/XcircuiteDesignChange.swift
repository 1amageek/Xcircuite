import DesignFlowKernel
import Foundation

/// A design change authored by an agent or a person.
///
/// Xcircuite admits, executes, and records a change exactly as its author wrote it.
/// It never derives the operation, the target, or a value.
public struct XcircuiteDesignChange: Codable, Sendable, Hashable {
    /// The schema version accepted by this implementation.
    public static let currentSchemaVersion = 1

    /// The schema version of the encoded change.
    public let schemaVersion: Int
    /// The identifier chosen by the author.
    public let changeID: String
    /// The run that records the change.
    public let runID: String
    /// The agent or person who decided the change.
    public let author: FlowRunActor
    /// Retained artifacts on which the author based the decision.
    public let basis: [FlowArtifactBinding]
    /// The retained artifact holding the exact content to apply.
    public let mutationInputArtifact: FlowArtifactBinding
    /// The target database, the exact base revision, and the resource budget.
    public let editScope: XcircuiteDesignEditScope
    /// The registered operation that applies the change.
    public let operationKey: XcircuiteOperationKey
    /// The handler version the author wrote the change for.
    public let handlerVersion: String
    /// The schema of the mutation input.
    public let inputSchemaID: String
    /// The verification the author requires for the candidate.
    public let verificationRequirements: [XcircuiteVerificationRequirement]

    /// Creates a change from the decisions of its author.
    public init(
        changeID: String,
        runID: String,
        author: FlowRunActor,
        basis: [FlowArtifactBinding] = [],
        mutationInputArtifact: FlowArtifactBinding,
        editScope: XcircuiteDesignEditScope,
        operationKey: XcircuiteOperationKey,
        handlerVersion: String,
        inputSchemaID: String,
        verificationRequirements: [XcircuiteVerificationRequirement]
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.changeID = changeID
        self.runID = runID
        self.author = author
        self.basis = basis
        self.mutationInputArtifact = mutationInputArtifact
        self.editScope = editScope
        self.operationKey = operationKey
        self.handlerVersion = handlerVersion
        self.inputSchemaID = inputSchemaID
        self.verificationRequirements = verificationRequirements
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case changeID
        case runID
        case author
        case basis
        case mutationInputArtifact
        case editScope
        case operationKey
        case handlerVersion
        case inputSchemaID
        case verificationRequirements
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected design change schema version \(Self.currentSchemaVersion)."
            )
        }
        changeID = try container.decode(String.self, forKey: .changeID)
        runID = try container.decode(String.self, forKey: .runID)
        author = try container.decode(FlowRunActor.self, forKey: .author)
        basis = try container.decode([FlowArtifactBinding].self, forKey: .basis)
        mutationInputArtifact = try container.decode(
            FlowArtifactBinding.self,
            forKey: .mutationInputArtifact
        )
        editScope = try container.decode(XcircuiteDesignEditScope.self, forKey: .editScope)
        operationKey = try container.decode(XcircuiteOperationKey.self, forKey: .operationKey)
        handlerVersion = try container.decode(String.self, forKey: .handlerVersion)
        inputSchemaID = try container.decode(String.self, forKey: .inputSchemaID)
        verificationRequirements = try container.decode(
            [XcircuiteVerificationRequirement].self,
            forKey: .verificationRequirements
        )
    }
}
