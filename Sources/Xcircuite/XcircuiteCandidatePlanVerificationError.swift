import Foundation
import DesignFlowKernel

public enum XcircuiteCandidatePlanVerificationError: Error, LocalizedError, Equatable {
    case missingCandidatePlanReference
    case artifactNotFound(runID: String, artifactID: String)
    case invalidArtifactReference(path: String, reason: String)
    case artifactIntegrityFailed(path: String, status: FlowArtifactVerificationStatus, message: String)
    case artifactProducerRunMismatch(expected: String, actual: String?)
    case runMismatch(expected: String, actual: String)
    case invalidArtifactPayload(path: String, reason: String)
    case stalePlanVerification(String)
    case approvalRequirementNotFound(String)
    case databaseBoundVerificationRequired

    public var errorDescription: String? {
        switch self {
        case .missingCandidatePlanReference:
            "Candidate plan verification requires a candidate plan artifact ID or path."
        case .artifactNotFound(let runID, let artifactID):
            "Run \(runID) does not contain artifact \(artifactID)."
        case .invalidArtifactReference(let path, let reason):
            "Candidate plan verification artifact reference \(path) is invalid: \(reason)"
        case .artifactIntegrityFailed(let path, let status, let message):
            "Candidate plan verification artifact \(path) failed integrity verification with status \(status.rawValue): \(message)"
        case .artifactProducerRunMismatch(let expected, let actual):
            "Candidate plan verification artifact producer run mismatch: expected \(expected), got \(actual ?? "<missing>")."
        case .runMismatch(let expected, let actual):
            "Candidate plan verification run mismatch: expected \(expected), got \(actual)."
        case .invalidArtifactPayload(let path, let reason):
            "Candidate plan verification artifact \(path) has an invalid payload: \(reason)"
        case .stalePlanVerification(let reason):
            "Candidate plan verification is stale: \(reason)"
        case .approvalRequirementNotFound(let approvalID):
            "Candidate plan verification does not require approval \(approvalID)."
        case .databaseBoundVerificationRequired:
            "Post-execution verification requires an exact candidate commit, common FlowRuntime dispatch request, and candidate-bound evidence contract."
        }
    }
}
