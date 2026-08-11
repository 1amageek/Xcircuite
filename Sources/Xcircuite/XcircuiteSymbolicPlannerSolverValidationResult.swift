import CircuiteFoundation
import Foundation
import DesignFlowKernel

public struct XcircuiteSymbolicPlannerSolverValidationResult: Codable, Sendable, Hashable {
    public var schemaVersion: Int
    public var status: String
    public var runID: String
    public var toolID: String
    public var policyID: String
    public var expectedActionIDs: [String]
    public var observedActionIDs: [String]
    public var requireGoalCoverage: Bool
    public var requireOptimality: Bool
    public var maximumSolverCost: Double?
    public var requireNativeCertificate: Bool
    public var requireProofValidation: Bool
    public var goalCoverageStatus: String?
    public var missingGoalAtoms: [String]
    public var nativeCertificate: XcircuiteSymbolicPlannerSolverCertificateParseResult?
    public var solverMetadata: XcircuiteSymbolicPlannerSolverMetadata?
    public var planCostEvaluation: XcircuiteSymbolicPlannerPlanCostEvaluation?
    public var planReplayValidation: XcircuiteSymbolicPlannerPlanReplayValidation?
    public var proofValidation: XcircuiteSymbolicPlannerProofValidation?
    public var solverResult: XcircuiteSymbolicPlannerSolverResult
    public var planReplayValidationArtifact: FlowArtifactBinding?
    public var proofValidationArtifact: FlowArtifactBinding?
    public var nativeCertificateArtifact: FlowArtifactBinding?
    public var planVerificationArtifact: FlowArtifactBinding?
    public var validationArtifact: FlowArtifactBinding?
    public var diagnostics: [XcircuiteSymbolicPlannerSolverDiagnostic]

    func attachingValidationArtifact(
        _ artifact: FlowArtifactBinding
    ) -> XcircuiteSymbolicPlannerSolverValidationResult {
        var result = self
        result.validationArtifact = artifact
        return result
    }

    func detachingValidationArtifactReferencesForPersistence()
        -> XcircuiteSymbolicPlannerSolverValidationResult
    {
        var result = self
        result.validationArtifact = nil
        return result
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case status
        case runID
        case toolID
        case policyID
        case expectedActionIDs
        case observedActionIDs
        case requireGoalCoverage
        case requireOptimality
        case maximumSolverCost
        case requireNativeCertificate
        case requireProofValidation
        case goalCoverageStatus
        case missingGoalAtoms
        case nativeCertificate
        case solverMetadata
        case planCostEvaluation
        case planReplayValidation
        case proofValidation
        case solverResult
        case planReplayValidationArtifact
        case proofValidationArtifact
        case nativeCertificateArtifact
        case planVerificationArtifact
        case validationArtifact
        case diagnostics
    }

    public init(
        schemaVersion: Int = 2,
        status: String,
        runID: String,
        toolID: String,
        policyID: String,
        expectedActionIDs: [String],
        observedActionIDs: [String],
        requireGoalCoverage: Bool,
        requireOptimality: Bool = false,
        maximumSolverCost: Double? = nil,
        requireNativeCertificate: Bool = false,
        requireProofValidation: Bool = false,
        goalCoverageStatus: String?,
        missingGoalAtoms: [String],
        nativeCertificate: XcircuiteSymbolicPlannerSolverCertificateParseResult? = nil,
        solverMetadata: XcircuiteSymbolicPlannerSolverMetadata? = nil,
        planCostEvaluation: XcircuiteSymbolicPlannerPlanCostEvaluation? = nil,
        planReplayValidation: XcircuiteSymbolicPlannerPlanReplayValidation? = nil,
        proofValidation: XcircuiteSymbolicPlannerProofValidation? = nil,
        solverResult: XcircuiteSymbolicPlannerSolverResult,
        planReplayValidationArtifact: FlowArtifactBinding? = nil,
        proofValidationArtifact: FlowArtifactBinding? = nil,
        nativeCertificateArtifact: FlowArtifactBinding? = nil,
        planVerificationArtifact: FlowArtifactBinding?,
        validationArtifact: FlowArtifactBinding? = nil,
        diagnostics: [XcircuiteSymbolicPlannerSolverDiagnostic]
    ) {
        self.schemaVersion = schemaVersion
        self.status = status
        self.runID = runID
        self.toolID = toolID
        self.policyID = policyID
        self.expectedActionIDs = expectedActionIDs
        self.observedActionIDs = observedActionIDs
        self.requireGoalCoverage = requireGoalCoverage
        self.requireOptimality = requireOptimality
        self.maximumSolverCost = maximumSolverCost
        self.requireNativeCertificate = requireNativeCertificate
        self.requireProofValidation = requireProofValidation
        self.goalCoverageStatus = goalCoverageStatus
        self.missingGoalAtoms = missingGoalAtoms
        self.nativeCertificate = nativeCertificate
        self.solverMetadata = solverMetadata
        self.planCostEvaluation = planCostEvaluation
        self.planReplayValidation = planReplayValidation
        self.proofValidation = proofValidation
        self.solverResult = solverResult
        self.planReplayValidationArtifact = planReplayValidationArtifact
        self.proofValidationArtifact = proofValidationArtifact
        self.nativeCertificateArtifact = nativeCertificateArtifact
        self.planVerificationArtifact = planVerificationArtifact
        self.validationArtifact = validationArtifact
        self.diagnostics = diagnostics
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == 2 else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Unsupported symbolic planner solver validation schema version: \(schemaVersion)."
            )
        }
        self.init(
            schemaVersion: schemaVersion,
            status: try container.decode(String.self, forKey: .status),
            runID: try container.decode(String.self, forKey: .runID),
            toolID: try container.decode(String.self, forKey: .toolID),
            policyID: try container.decode(String.self, forKey: .policyID),
            expectedActionIDs: try container.decode([String].self, forKey: .expectedActionIDs),
            observedActionIDs: try container.decode([String].self, forKey: .observedActionIDs),
            requireGoalCoverage: try container.decode(Bool.self, forKey: .requireGoalCoverage),
            requireOptimality: try container.decode(Bool.self, forKey: .requireOptimality),
            maximumSolverCost: try container.decodeIfPresent(Double.self, forKey: .maximumSolverCost),
            requireNativeCertificate: try container.decode(Bool.self, forKey: .requireNativeCertificate),
            requireProofValidation: try container.decode(Bool.self, forKey: .requireProofValidation),
            goalCoverageStatus: try container.decodeIfPresent(String.self, forKey: .goalCoverageStatus),
            missingGoalAtoms: try container.decode([String].self, forKey: .missingGoalAtoms),
            nativeCertificate: try container.decodeIfPresent(
                XcircuiteSymbolicPlannerSolverCertificateParseResult.self,
                forKey: .nativeCertificate
            ),
            solverMetadata: try container.decodeIfPresent(
                XcircuiteSymbolicPlannerSolverMetadata.self,
                forKey: .solverMetadata
            ),
            planCostEvaluation: try container.decodeIfPresent(
                XcircuiteSymbolicPlannerPlanCostEvaluation.self,
                forKey: .planCostEvaluation
            ),
            planReplayValidation: try container.decodeIfPresent(
                XcircuiteSymbolicPlannerPlanReplayValidation.self,
                forKey: .planReplayValidation
            ),
            proofValidation: try container.decodeIfPresent(
                XcircuiteSymbolicPlannerProofValidation.self,
                forKey: .proofValidation
            ),
            solverResult: try container.decode(XcircuiteSymbolicPlannerSolverResult.self, forKey: .solverResult),
            planReplayValidationArtifact: try container.decodeIfPresent(
                FlowArtifactBinding.self,
                forKey: .planReplayValidationArtifact
            ),
            proofValidationArtifact: try container.decodeIfPresent(
                FlowArtifactBinding.self,
                forKey: .proofValidationArtifact
            ),
            nativeCertificateArtifact: try container.decodeIfPresent(
                FlowArtifactBinding.self,
                forKey: .nativeCertificateArtifact
            ),
            planVerificationArtifact: try container.decodeIfPresent(
                FlowArtifactBinding.self,
                forKey: .planVerificationArtifact
            ),
            validationArtifact: try container.decodeIfPresent(
                FlowArtifactBinding.self,
                forKey: .validationArtifact
            ),
            diagnostics: try container.decode(
                [XcircuiteSymbolicPlannerSolverDiagnostic].self,
                forKey: .diagnostics
            )
        )
    }
}
