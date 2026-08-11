import DesignFlowKernel
import Foundation

public protocol XcircuiteOperationReadinessEvidenceVerifying: Sendable {
    func verifyBehavioralEvidence(
        _ evidenceArtifact: FlowArtifactBinding,
        for registration: XcircuiteOperationRegistration,
        maximumArtifactByteCount: UInt64
    ) async throws -> XcircuiteVerifiedOperationBehavioralEvidence

    func verifyProductionQualification(
        recordArtifact: FlowArtifactBinding,
        supportingArtifacts: [FlowArtifactBinding],
        expectedToolID: String,
        for registration: XcircuiteOperationRegistration,
        behavioralEvidence: XcircuiteVerifiedOperationBehavioralEvidence,
        evaluatedAt: Date,
        maximumArtifactByteCount: UInt64
    ) async throws -> XcircuiteVerifiedOperationProductionQualification
}
