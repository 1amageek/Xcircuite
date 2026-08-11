import DesignFlowKernel

/// A resolver-issued capability proving that the retained import evidence was
/// re-read from one exact run before candidate submission.
public struct XcircuiteVerifiedImportStageResult: Sendable, Hashable {
    public let evidence: XcircuiteRetainedImportStageResult

    init(evidence: XcircuiteRetainedImportStageResult) {
        self.evidence = evidence
    }

    public var result: FlowStageResult { evidence.result }
    public var artifact: FlowArtifactBinding { evidence.artifact }
    public var sourceRunID: String { evidence.sourceRunID }
}
