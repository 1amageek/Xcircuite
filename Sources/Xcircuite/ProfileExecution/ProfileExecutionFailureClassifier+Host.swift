import Foundation

extension ProfileExecutionFailureClassifier {
    func workspace(_ error: XcircuiteWorkspaceStoreError) -> Cause {
        switch error {
        case .projectRootIsNotAbsolute: Cause("PROFILE_ROOT_NOT_ABSOLUTE")
        case .projectRootIsNotDirectory: Cause("PROFILE_ROOT_NOT_DIRECTORY")
        case .createDirectoryFailed(let reason): Cause("PROFILE_DIRECTORY_CREATE_FAILED", ["reason": reason])
        case .invalidRelativePath(let path): Cause("PROFILE_INVALID_RELATIVE_PATH", ["path": path])
        case .pathOutsideWorkspace(let path): Cause("PROFILE_PATH_OUTSIDE_WORKSPACE", ["path": path])
        case .invalidArtifactLocation(let path): Cause("PROFILE_INVALID_ARTIFACT_LOCATION", ["path": path])
        case .artifactOutsideRun(let path, let runID): Cause("PROFILE_ARTIFACT_OUTSIDE_RUN", ["path": path, "runID": runID])
        case .reservedRunControlPath(let path): Cause("PROFILE_RESERVED_CONTROL_PATH", ["path": path])
        case .terminalRunArtifactMutation(let runID, let path): Cause("PROFILE_TERMINAL_RUN_MUTATION", ["path": path, "runID": runID])
        case .projectArtifactChanged(let path): Cause("PROFILE_PROJECT_ARTIFACT_CHANGED", ["path": path])
        case .missingArtifact(let path): Cause("PROFILE_ARTIFACT_MISSING", ["path": path])
        case .artifactAlreadyExists(let path): Cause("PROFILE_ARTIFACT_EXISTS", ["path": path])
        case .immutableArtifactConflict(let path): Cause("PROFILE_IMMUTABLE_ARTIFACT_CONFLICT", ["path": path])
        case .appendOnlyArtifactConflict(let path): Cause("PROFILE_APPEND_ONLY_CONFLICT", ["path": path])
        case .artifactIntegrityFailed(let path, let issues): Cause("PROFILE_ARTIFACT_INTEGRITY_FAILED", ["path": path, "issues": issues.map { $0.code.rawValue }.joined(separator: ",")])
        case .symbolicWorkspaceRoot(let path): Cause("PROFILE_SYMBOLIC_WORKSPACE_ROOT", ["path": path])
        case .lockFailed(let reason): Cause("PROFILE_LOCK_FAILED", ["reason": reason])
        case .readFailed(let reason): Cause("PROFILE_READ_FAILED", ["reason": reason])
        case .writeFailed(let reason): Cause("PROFILE_WRITE_FAILED", ["reason": reason])
        case .encodeFailed(let reason): Cause("PROFILE_ENCODE_FAILED", ["reason": reason])
        case .decodeFailed(let reason): Cause("PROFILE_DECODE_FAILED", ["reason": reason])
        case .invalidProjectManifest(let reason): Cause("PROFILE_INVALID_PROJECT_MANIFEST", ["reason": reason])
        case .invalidCancellationRequest(let reason): Cause("PROFILE_INVALID_CANCELLATION_REQUEST", ["reason": reason])
        case .runManifestCannotBeProjectFile(let path): Cause("PROFILE_RUN_MANIFEST_PROJECT_FILE", ["path": path])
        case .unsafeProjectPath(let path): Cause("PROFILE_UNSAFE_PROJECT_PATH", ["path": path])
        }
    }
}
