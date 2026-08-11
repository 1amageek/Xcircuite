import Foundation

public enum XcircuiteFlowCLIError: Error {
    case usage
    case unknownCommand(String)
    case unknownOption(String)
    case missingOption(String)
    case missingValue(String)
    case invalidValue(option: String, value: String)
    case selectedSuggestedActionNotRunnable(String)
    case workspaceInitializationFailed(String)
    case databaseHostConfigurationFailed(String)
    case databaseHostConfigurationAndCleanupFailed(
        configuration: String,
        cleanup: String
    )
    case databaseHostCleanupFailed(primary: String?, cleanup: String)
    case databaseCreationUnavailable
    case databaseCreationFailed(String)
    case databaseCreationMountPersistenceFailed(
        mountID: String,
        databaseID: String,
        requestDigest: String,
        reason: String
    )
    case databaseOpenUnavailable
    case databaseOpenFailed(String)
    case databaseOpenAndCleanupFailed(
        open: String,
        providerProfileIDs: [String]
    )
    case databaseBoundCandidateExecutionUnavailable
    case databaseBoundCandidateExecutionFailed(String)
    case candidateVerificationFailed(String)
    case databaseExecutionAndCleanupFailed(
        execution: String,
        providerProfileIDs: [String]
    )
    case databaseWorkspaceCleanupFailed([String])
    case databaseEditContextResolutionUnavailable
    case databaseEditContextResolutionFailed(String)
    case databaseEditContextResolutionAndCleanupFailed(
        resolution: String,
        providerProfileIDs: [String]
    )
    case databaseQueryUnavailable
    case databaseQueryFailed(String)
    case databaseQueryAndCleanupFailed(
        query: String,
        providerProfileIDs: [String]
    )
    case databaseServiceUnavailable
    case databaseServiceFailed(String)
    case databaseServiceAndCleanupFailed(
        service: String,
        cleanup: [String]
    )
    case databaseDiffUnavailable
    case databaseDiffFailed(String)
    case databaseDiffAndCleanupFailed(
        diff: String,
        providerProfileIDs: [String]
    )
    case databaseMergeAssessmentUnavailable
    case databaseMergeAssessmentFailed(String)
    case databaseMergeAssessmentAndCleanupFailed(
        assessment: String,
        providerProfileIDs: [String]
    )
    case databaseMergePublicationUnavailable
    case databaseMergePublicationFailed(String)
    case databaseMergePublicationAndCleanupFailed(
        publication: String,
        providerProfileIDs: [String]
    )
    case databaseExportUnavailable
    case databaseExportFailed(String)
    case databaseExportAndCleanupFailed(
        export: String,
        providerProfileIDs: [String]
    )
    case databaseRetentionUnavailable
    case databaseRetentionFailed(String)
    case databaseRetentionAndCleanupFailed(
        operation: String,
        providerProfileIDs: [String]
    )
    case candidatePromotionUnavailable
    case candidatePromotionFailed(String)
    case candidatePromotionAndCleanupFailed(
        promotion: String,
        providerProfileIDs: [String]
    )
    case releaseInspectionFailed(String)
    case encodeFailed(String)
    case readFailed(String)
    case writeFailed(String)

    public var exitCode: Int {
        switch self {
        case .usage, .unknownCommand, .unknownOption, .missingOption, .missingValue, .invalidValue,
             .selectedSuggestedActionNotRunnable:
            64
        case .databaseHostConfigurationFailed,
             .databaseHostConfigurationAndCleanupFailed:
            78
        case .databaseBoundCandidateExecutionUnavailable,
             .databaseCreationUnavailable,
             .databaseOpenUnavailable,
             .databaseEditContextResolutionUnavailable,
             .databaseQueryUnavailable,
             .databaseServiceUnavailable,
             .databaseDiffUnavailable,
             .databaseMergeAssessmentUnavailable,
             .databaseMergePublicationUnavailable,
             .databaseExportUnavailable,
             .databaseRetentionUnavailable,
             .candidatePromotionUnavailable:
            69
        case .databaseCreationFailed,
             .databaseCreationMountPersistenceFailed,
             .databaseOpenFailed,
             .databaseOpenAndCleanupFailed,
             .databaseBoundCandidateExecutionFailed,
             .candidateVerificationFailed,
             .databaseExecutionAndCleanupFailed,
             .databaseWorkspaceCleanupFailed,
             .workspaceInitializationFailed,
             .databaseEditContextResolutionFailed,
             .databaseEditContextResolutionAndCleanupFailed,
             .databaseQueryFailed,
             .databaseQueryAndCleanupFailed,
             .databaseServiceFailed,
             .databaseServiceAndCleanupFailed,
             .databaseDiffFailed,
             .databaseDiffAndCleanupFailed,
             .databaseMergeAssessmentFailed,
             .databaseMergeAssessmentAndCleanupFailed,
             .databaseMergePublicationFailed,
             .databaseMergePublicationAndCleanupFailed,
             .databaseExportFailed,
             .databaseExportAndCleanupFailed,
             .databaseRetentionFailed,
             .databaseRetentionAndCleanupFailed,
             .candidatePromotionFailed,
             .candidatePromotionAndCleanupFailed,
             .databaseHostCleanupFailed,
             .releaseInspectionFailed,
             .encodeFailed,
             .readFailed,
             .writeFailed:
            1
        }
    }

    public var message: String {
        switch self {
        case .usage:
            XcircuiteFlowCLICommand.usageText
        case .unknownCommand(let command):
            "Unknown command: \(command)"
        case .unknownOption(let option):
            "Unknown option: \(option)"
        case .missingOption(let option):
            "Missing required option: \(option)"
        case .missingValue(let option):
            "Missing value after option: \(option)"
        case .invalidValue(let option, let value):
            "Invalid value after option \(option): \(value)"
        case .selectedSuggestedActionNotRunnable(let reason):
            "Selected suggested action is not runnable: \(reason)"
        case .workspaceInitializationFailed(let reason):
            "Workspace initialization failed: \(reason)"
        case .databaseHostConfigurationFailed(let reason):
            "Standalone database host configuration failed: \(reason)"
        case .databaseHostConfigurationAndCleanupFailed(
            let configuration,
            let cleanup
        ):
            "Standalone database host configuration failed: \(configuration). Artifact-root cleanup also failed: \(cleanup)"
        case .databaseHostCleanupFailed(let primary, let cleanup):
            if let primary {
                "Command failed: \(primary). Standalone database host cleanup also failed: \(cleanup)"
            } else {
                "Standalone database host cleanup failed: \(cleanup)"
            }
        case .databaseCreationUnavailable:
            "Database creation requires an injected authenticated database creator."
        case .databaseCreationFailed(let reason):
            "Database creation failed: \(reason)"
        case .databaseCreationMountPersistenceFailed(
            let mountID,
            let databaseID,
            let requestDigest,
            let reason
        ):
            "Database \(databaseID) was created for mount \(mountID) with request digest \(requestDigest), but the secret-free workspace mount could not be persisted: \(reason). Retry the same creation request to reconcile and persist the mount."
        case .databaseOpenUnavailable:
            "Database open requires an injected authenticated workspace host."
        case .databaseOpenFailed(let reason):
            "Database open failed: \(reason)"
        case .databaseOpenAndCleanupFailed(let open, let providerProfileIDs):
            "Database open failed: \(open). Workspace cleanup also failed for provider profiles: \(providerProfileIDs.joined(separator: ", "))"
        case .databaseBoundCandidateExecutionUnavailable:
            "Candidate execution requires a database-bound host runtime with an exact mount, authorization subject scope, operation registry, and DesignDatabaseHandle."
        case .databaseBoundCandidateExecutionFailed(let reason):
            "Database-bound candidate execution failed: \(reason)"
        case .candidateVerificationFailed(let reason):
            "Candidate verification failed: \(reason)"
        case .databaseExecutionAndCleanupFailed(
            let execution,
            let providerProfileIDs
        ):
            "Database-bound candidate execution failed: \(execution). Workspace cleanup also failed for provider profiles: \(providerProfileIDs.joined(separator: ", "))"
        case .databaseWorkspaceCleanupFailed(let providerProfileIDs):
            "Database workspace cleanup failed for provider profiles: \(providerProfileIDs.joined(separator: ", "))"
        case .databaseEditContextResolutionUnavailable:
            "Database edit-context resolution requires an injected authenticated workspace host."
        case .databaseEditContextResolutionFailed(let reason):
            "Database edit-context resolution failed: \(reason)"
        case .databaseEditContextResolutionAndCleanupFailed(
            let resolution,
            let providerProfileIDs
        ):
            "Database edit-context resolution failed: \(resolution). Workspace cleanup also failed for provider profiles: \(providerProfileIDs.joined(separator: ", "))"
        case .databaseQueryUnavailable:
            "Database query requires an injected authenticated workspace host."
        case .databaseQueryFailed(let reason):
            "Database snapshot query failed: \(reason)"
        case .databaseQueryAndCleanupFailed(let query, let providerProfileIDs):
            "Database snapshot query failed: \(query). Workspace cleanup also failed for provider profiles: \(providerProfileIDs.joined(separator: ", "))"
        case .databaseServiceUnavailable:
            "Database service hosting requires an injected authenticated workspace host."
        case .databaseServiceFailed(let reason):
            "Database service failed: \(reason)"
        case .databaseServiceAndCleanupFailed(let service, let cleanup):
            "Database service failed: \(service). Ordered cleanup also failed: \(cleanup.joined(separator: "; "))"
        case .databaseDiffUnavailable:
            "Database revision diff requires an injected authenticated workspace host."
        case .databaseDiffFailed(let reason):
            "Database revision diff failed: \(reason)"
        case .databaseDiffAndCleanupFailed(let diff, let providerProfileIDs):
            "Database revision diff failed: \(diff). Workspace cleanup also failed for provider profiles: \(providerProfileIDs.joined(separator: ", "))"
        case .databaseMergeAssessmentUnavailable:
            "Database merge assessment requires an injected authenticated workspace host."
        case .databaseMergeAssessmentFailed(let reason):
            "Database merge assessment failed: \(reason)"
        case .databaseMergeAssessmentAndCleanupFailed(
            let assessment,
            let providerProfileIDs
        ):
            "Database merge assessment failed: \(assessment). Workspace cleanup also failed for provider profiles: \(providerProfileIDs.joined(separator: ", "))"
        case .databaseMergePublicationUnavailable:
            "Database merge publication requires an injected authenticated workspace host."
        case .databaseMergePublicationFailed(let reason):
            "Database merge publication failed: \(reason)"
        case .databaseMergePublicationAndCleanupFailed(
            let publication,
            let providerProfileIDs
        ):
            "Database merge publication failed: \(publication). Workspace cleanup also failed for provider profiles: \(providerProfileIDs.joined(separator: ", "))"
        case .databaseExportUnavailable:
            "Database revision export requires an injected authenticated workspace host."
        case .databaseExportFailed(let reason):
            "Database revision export failed: \(reason)"
        case .databaseExportAndCleanupFailed(
            let export,
            let providerProfileIDs
        ):
            "Database revision export failed: \(export). Workspace cleanup also failed for provider profiles: \(providerProfileIDs.joined(separator: ", "))"
        case .databaseRetentionUnavailable:
            "Database retention requires an injected authenticated workspace host."
        case .databaseRetentionFailed(let reason):
            "Database retention failed: \(reason)"
        case .databaseRetentionAndCleanupFailed(
            let operation,
            let providerProfileIDs
        ):
            "Database retention failed: \(operation). Workspace cleanup also failed for provider profiles: \(providerProfileIDs.joined(separator: ", "))"
        case .candidatePromotionUnavailable:
            "Candidate reference promotion requires an injected authenticated workspace host."
        case .candidatePromotionFailed(let reason):
            "Candidate reference promotion failed: \(reason)"
        case .candidatePromotionAndCleanupFailed(
            let promotion,
            let providerProfileIDs
        ):
            "Candidate reference promotion failed: \(promotion). Workspace cleanup also failed for provider profiles: \(providerProfileIDs.joined(separator: ", "))"
        case .releaseInspectionFailed(let reason):
            "Release bundle inspection failed: \(reason)"
        case .encodeFailed(let reason):
            "Failed to encode output: \(reason)"
        case .readFailed(let reason):
            "Failed to read input: \(reason)"
        case .writeFailed(let reason):
            "Failed to write output: \(reason)"
        }
    }
}
