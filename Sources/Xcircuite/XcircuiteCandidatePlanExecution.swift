import Foundation
import CircuiteFoundation
import DesignFlowKernel

public struct XcircuiteCandidatePlanExecution: Codable, Sendable, Hashable {
    public static let currentSchemaVersion = 3

    public let schemaVersion: Int
    public var runID: String
    public var problemID: String
    public var planID: String
    public var status: String
    public var candidatePlanRef: ArtifactReference
    public var stepResults: [XcircuiteCandidatePlanExecutionStepResult]
    public var artifactBindings: [FlowArtifactBinding]
    public var artifactReferences: [ArtifactReference] { artifactBindings.map(\.reference) }
    public var executionCoverage: XcircuiteCandidatePlanExecutionCoverage
    public var designDiffBinding: FlowArtifactBinding?
    public var designDiffRef: ArtifactReference? { designDiffBinding?.reference }
    public var diagnostics: [XcircuitePlanVerificationDiagnostic]
    public var nextActions: [String]

    public init(
        runID: String,
        problemID: String,
        planID: String,
        status: String,
        candidatePlanRef: ArtifactReference,
        stepResults: [XcircuiteCandidatePlanExecutionStepResult],
        artifactBindings: [FlowArtifactBinding],
        executionCoverage: XcircuiteCandidatePlanExecutionCoverage = XcircuiteCandidatePlanExecutionCoverage(
            status: "not-evaluated",
            requiredFamilyIDs: [],
            coveredFamilyIDs: [],
            missingFamilyIDs: [],
            familyCoverage: [],
            producedArtifactIDs: []
        ),
        designDiffBinding: FlowArtifactBinding? = nil,
        diagnostics: [XcircuitePlanVerificationDiagnostic],
        nextActions: [String]
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.runID = runID
        self.problemID = problemID
        self.planID = planID
        self.status = status
        self.candidatePlanRef = candidatePlanRef
        self.stepResults = stepResults
        self.artifactBindings = artifactBindings
        self.executionCoverage = executionCoverage
        self.designDiffBinding = designDiffBinding
        self.diagnostics = diagnostics
        self.nextActions = nextActions
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case runID
        case problemID
        case planID
        case status
        case candidatePlanRef
        case stepResults
        case artifactBindings
        case executionCoverage
        case designDiffBinding
        case diagnostics
        case nextActions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedSchemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard decodedSchemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected candidate plan execution schema version \(Self.currentSchemaVersion)."
            )
        }
        self.schemaVersion = Self.currentSchemaVersion
        self.runID = try container.decode(String.self, forKey: .runID)
        self.problemID = try container.decode(String.self, forKey: .problemID)
        self.planID = try container.decode(String.self, forKey: .planID)
        self.status = try container.decode(String.self, forKey: .status)
        self.candidatePlanRef = try container.decode(ArtifactReference.self, forKey: .candidatePlanRef)
        self.stepResults = try container.decode(
            [XcircuiteCandidatePlanExecutionStepResult].self,
            forKey: .stepResults
        )
        self.artifactBindings = try container.decode(
            [FlowArtifactBinding].self,
            forKey: .artifactBindings
        )
        self.executionCoverage = try container.decode(
            XcircuiteCandidatePlanExecutionCoverage.self,
            forKey: .executionCoverage
        )
        self.designDiffBinding = try container.decodeIfPresent(
            FlowArtifactBinding.self,
            forKey: .designDiffBinding
        )
        self.diagnostics = try container.decode([XcircuitePlanVerificationDiagnostic].self, forKey: .diagnostics)
        self.nextActions = try container.decode([String].self, forKey: .nextActions)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(runID, forKey: .runID)
        try container.encode(problemID, forKey: .problemID)
        try container.encode(planID, forKey: .planID)
        try container.encode(status, forKey: .status)
        try container.encode(candidatePlanRef, forKey: .candidatePlanRef)
        try container.encode(stepResults, forKey: .stepResults)
        try container.encode(artifactBindings, forKey: .artifactBindings)
        try container.encode(executionCoverage, forKey: .executionCoverage)
        try container.encodeIfPresent(designDiffBinding, forKey: .designDiffBinding)
        try container.encode(diagnostics, forKey: .diagnostics)
        try container.encode(nextActions, forKey: .nextActions)
    }

}
