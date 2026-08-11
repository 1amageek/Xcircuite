import DesignFlowKernel

public struct XcircuiteVerifiedOperationBehavioralEvidence: Sendable, Hashable {
    public let evidence: XcircuiteOperationBehavioralEvidence
    public let evidenceArtifact: FlowArtifactBinding
    public let verifiedArtifactBindings: [FlowArtifactBinding]

    init(
        evidence: XcircuiteOperationBehavioralEvidence,
        evidenceArtifact: FlowArtifactBinding,
        verifiedArtifactBindings: [FlowArtifactBinding]
    ) {
        self.evidence = evidence
        self.evidenceArtifact = evidenceArtifact
        self.verifiedArtifactBindings = verifiedArtifactBindings
    }

    public var operationKey: XcircuiteOperationKey { evidence.operationKey }
    public var handlerVersion: String { evidence.handlerVersion }
    public var handlerIdentity: String { evidence.handlerIdentity }
}
