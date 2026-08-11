import CircuiteFoundation
import Foundation

enum XcircuiteRunArtifactBindingResolutionError:
    Error,
    Sendable,
    Equatable,
    LocalizedError
{
    case ledgerIdentityMismatch(
        expected: String,
        ledger: String,
        manifest: String
    )
    case availabilityBindingCount(artifactID: ArtifactID, count: Int)
    case integrityFailed(artifactID: ArtifactID, issueCodes: [String])
    case retainedStageResultCount(stageID: String, count: Int)
    case retainedStageResultTooLarge(
        logicalID: String,
        actual: UInt64,
        maximum: UInt64
    )
    case retainedStageResultIntegrityFailed(
        logicalID: String,
        issueCodes: [String]
    )
    case retainedStageResultDecodeFailed(logicalID: String, reason: String)
    case retainedStageResultIdentityMismatch(expected: String, actual: String)

    var errorDescription: String? {
        switch self {
        case .ledgerIdentityMismatch(let expected, let ledger, let manifest):
            return "Expected run \(expected), but loaded ledger \(ledger) with manifest \(manifest)."
        case .availabilityBindingCount(let artifactID, let count):
            return "Expected one availability binding for artifact \(artifactID.description), found \(count)."
        case .integrityFailed(let artifactID, let issueCodes):
            return "Artifact \(artifactID.description) failed exact binding verification: \(issueCodes.joined(separator: ", "))."
        case .retainedStageResultCount(let stageID, let count):
            return "Expected one retained result for stage \(stageID), found \(count)."
        case .retainedStageResultTooLarge(let logicalID, let actual, let maximum):
            return "Retained stage result \(logicalID) uses \(actual) bytes, exceeding \(maximum)."
        case .retainedStageResultIntegrityFailed(let logicalID, let issueCodes):
            return "Retained stage result \(logicalID) failed integrity verification: \(issueCodes.joined(separator: ", "))."
        case .retainedStageResultDecodeFailed(let logicalID, let reason):
            return "Retained stage result \(logicalID) could not be decoded: \(reason)."
        case .retainedStageResultIdentityMismatch(let expected, let actual):
            return "Expected retained stage result identity \(expected), found \(actual)."
        }
    }
}
