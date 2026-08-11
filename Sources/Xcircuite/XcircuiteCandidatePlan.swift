import DesignFlowKernel
import Foundation

public struct XcircuiteCandidatePlan: Codable, Sendable, Hashable {
    public static let currentSchemaVersion = 2

    public let schemaVersion: Int
    public let planID: String
    public let problemID: String
    public let runID: String
    public let sourceProblemRef: XcircuitePlanningReference
    public let sourceReferences: [XcircuitePlanningReference]
    public let mutationInputArtifact: FlowArtifactBinding
    public let editScope: XcircuiteDesignEditScope
    public let operationKey: XcircuiteOperationKey
    public let handlerVersion: String
    public let inputSchemaID: String
    public let parameterHints: [String: PlanningParameterValue]
    public let verificationRequirements: [XcircuiteVerificationRequirement]

    public init(
        planID: String,
        problemID: String,
        runID: String,
        sourceProblemRef: XcircuitePlanningReference,
        sourceReferences: [XcircuitePlanningReference],
        mutationInputArtifact: FlowArtifactBinding,
        editScope: XcircuiteDesignEditScope,
        operationKey: XcircuiteOperationKey,
        handlerVersion: String,
        inputSchemaID: String,
        parameterHints: [String: PlanningParameterValue],
        verificationRequirements: [XcircuiteVerificationRequirement]
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.planID = planID
        self.problemID = problemID
        self.runID = runID
        self.sourceProblemRef = sourceProblemRef
        self.sourceReferences = sourceReferences
        self.mutationInputArtifact = mutationInputArtifact
        self.editScope = editScope
        self.operationKey = operationKey
        self.handlerVersion = handlerVersion
        self.inputSchemaID = inputSchemaID
        self.parameterHints = parameterHints
        self.verificationRequirements = verificationRequirements
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case planID
        case problemID
        case runID
        case sourceProblemRef
        case sourceReferences
        case mutationInputArtifact
        case editScope
        case operationKey
        case handlerVersion
        case inputSchemaID
        case parameterHints
        case verificationRequirements
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected candidate plan schema version \(Self.currentSchemaVersion)."
            )
        }
        planID = try container.decode(String.self, forKey: .planID)
        problemID = try container.decode(String.self, forKey: .problemID)
        runID = try container.decode(String.self, forKey: .runID)
        sourceProblemRef = try container.decode(
            XcircuitePlanningReference.self,
            forKey: .sourceProblemRef
        )
        sourceReferences = try container.decode(
            [XcircuitePlanningReference].self,
            forKey: .sourceReferences
        )
        mutationInputArtifact = try container.decode(
            FlowArtifactBinding.self,
            forKey: .mutationInputArtifact
        )
        editScope = try container.decode(
            XcircuiteDesignEditScope.self,
            forKey: .editScope
        )
        operationKey = try container.decode(
            XcircuiteOperationKey.self,
            forKey: .operationKey
        )
        handlerVersion = try container.decode(String.self, forKey: .handlerVersion)
        inputSchemaID = try container.decode(String.self, forKey: .inputSchemaID)
        parameterHints = try container.decode(
            [String: PlanningParameterValue].self,
            forKey: .parameterHints
        )
        verificationRequirements = try container.decode(
            [XcircuiteVerificationRequirement].self,
            forKey: .verificationRequirements
        )
    }
}
