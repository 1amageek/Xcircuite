public enum XcircuiteStageArtifactBindingSelectionError:
    Error, Sendable, Hashable {
    case invalidStageID(String)
    case invalidArtifactID(String)
    case invalidPathSuffix(String)
    case artifactNotFound(stageID: String)
    case artifactAmbiguous(stageID: String, matchCount: Int)
}
