public enum XcircuiteRetainedImportStageResultError:
    Error,
    Sendable,
    Equatable
{
    case invalidSourceRunID(String)
    case unsuccessfulStageResult(stageID: String)
    case artifactLogicalIDMismatch(expected: String, actual: String)
    case artifactDescriptorMismatch(logicalID: String)
    case artifactLocationMismatch(runID: String, stageID: String)
}
