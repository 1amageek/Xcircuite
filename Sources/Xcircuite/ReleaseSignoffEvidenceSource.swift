import CircuiteFoundation
import DesignFlowKernel
import Foundation
import ReleaseCore

public struct ReleaseSignoffEvidenceSource: Sendable, Hashable, Codable {
    public var axis: ReleaseSignoffAxis
    public var producer: ReleaseSignoffEvidenceProducer
    public var requestArtifact: FlowArtifactBinding
    public var resultArtifact: FlowArtifactBinding
    public var executionInputs: [FlowArtifactBinding]
    public var derivedInputs: [FlowArtifactBinding]
    public var rawEvidence: [FlowArtifactBinding]
    public var manifestArtifact: FlowArtifactBinding?
    public var reportArtifact: FlowArtifactBinding?
    public var qualificationEvidence: [FlowArtifactBinding]
    public var qualificationArtifact: FlowArtifactBinding

    public init(
        axis: ReleaseSignoffAxis,
        producer: ReleaseSignoffEvidenceProducer,
        requestArtifact: FlowArtifactBinding,
        resultArtifact: FlowArtifactBinding,
        executionInputs: [FlowArtifactBinding] = [],
        derivedInputs: [FlowArtifactBinding] = [],
        rawEvidence: [FlowArtifactBinding] = [],
        manifestArtifact: FlowArtifactBinding? = nil,
        reportArtifact: FlowArtifactBinding? = nil,
        qualificationEvidence: [FlowArtifactBinding] = [],
        qualificationArtifact: FlowArtifactBinding
    ) {
        self.axis = axis
        self.producer = producer
        self.requestArtifact = requestArtifact
        self.resultArtifact = resultArtifact
        self.executionInputs = executionInputs
        self.derivedInputs = derivedInputs
        self.rawEvidence = rawEvidence
        self.manifestArtifact = manifestArtifact
        self.reportArtifact = reportArtifact
        self.qualificationEvidence = qualificationEvidence
        self.qualificationArtifact = qualificationArtifact
    }

    public var allArtifacts: [FlowArtifactBinding] {
        [requestArtifact, resultArtifact, qualificationArtifact]
            + executionInputs
            + derivedInputs
            + rawEvidence
            + [manifestArtifact, reportArtifact].compactMap { $0 }
            + qualificationEvidence
    }
}
