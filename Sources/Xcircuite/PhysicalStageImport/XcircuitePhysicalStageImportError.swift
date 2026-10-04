import CircuiteFoundation

public enum XcircuitePhysicalStageImportError: Error, Sendable, Equatable {
    case unsuccessfulStage(String)
    case sourceScopeMismatch(String)
    case retainedResultMismatch(String)
    case snapshotDEFPairingMismatch
    case metadataCollision(String)
    case undeclaredSourceArtifact(ArtifactReference)
    case sourceBudgetExceeded
    case readOnlyArtifactStore
}
