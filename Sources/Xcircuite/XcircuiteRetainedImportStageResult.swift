import DesignFlowKernel

/// A succeeded stage result paired with the exact artifact binding retained by
/// its flow run.
public struct XcircuiteRetainedImportStageResult:
    Codable,
    Sendable,
    Hashable
{
    public let sourceRunID: String
    public let result: FlowStageResult
    public let artifact: FlowArtifactBinding

    public init(
        sourceRunID: String,
        result: FlowStageResult,
        artifact: FlowArtifactBinding
    ) throws(XcircuiteRetainedImportStageResultError) {
        do {
            try FlowIdentifierValidator().validate(sourceRunID, kind: .runID)
        } catch {
            throw .invalidSourceRunID(String(describing: error))
        }
        guard result.status == .succeeded else {
            throw .unsuccessfulStageResult(stageID: result.stageID)
        }
        let expectedLogicalID = "\(result.stageID)-result"
        guard artifact.logicalID == expectedLogicalID else {
            throw .artifactLogicalIDMismatch(
                expected: expectedLogicalID,
                actual: artifact.logicalID
            )
        }
        guard artifact.role == .output,
              artifact.kind == .other,
              artifact.format == .json else {
            throw .artifactDescriptorMismatch(logicalID: artifact.logicalID)
        }
        if case .local(_, _, let relativePath) = artifact.availability {
            let expectedPath = ".xcircuite/runs/\(sourceRunID)/stages/\(result.stageID)/result.json"
            guard relativePath.stringValue == expectedPath else {
                throw .artifactLocationMismatch(
                    runID: sourceRunID,
                    stageID: result.stageID
                )
            }
        }
        self.sourceRunID = sourceRunID
        self.result = result
        self.artifact = artifact
    }

    private enum CodingKeys: String, CodingKey {
        case sourceRunID
        case result
        case artifact
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            sourceRunID: container.decode(String.self, forKey: .sourceRunID),
            result: container.decode(FlowStageResult.self, forKey: .result),
            artifact: container.decode(FlowArtifactBinding.self, forKey: .artifact)
        )
    }
}
