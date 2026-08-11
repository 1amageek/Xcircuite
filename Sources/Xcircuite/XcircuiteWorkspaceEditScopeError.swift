import CircuiteFoundation
import DesignDatabaseCore
import Foundation

public enum XcircuiteWorkspaceEditScopeError:
    Error,
    Sendable,
    LocalizedError
{
    case sessionClosed
    case mountUnavailable(XcircuiteDatabaseMountID)
    case baseRevisionDatabaseMismatch
    case missingAuthorizationGrant(DesignDatabaseAuthorizationGrant)
    case snapshotOpenFailed(DesignDatabaseError)
    case zeroResolutionBudget(String)
    case invalidResolutionBudget(String)
    case resolutionBudgetExceeded(resource: String, maximum: UInt64, actual: UInt64)
    case dependencyMountUnavailable(DesignDatabaseID)
    case dependencyReadGrantMissing(XcircuiteDatabaseMountID)
    case dependencySnapshotOpenFailed(
        revision: DesignRevisionReference,
        error: DesignDatabaseError
    )
    case dependencyCycle(DesignRevisionReference)
    case dependencySchemaBundleMismatch(DesignRevisionReference)
    case dependencyLockInvalid(
        revision: DesignRevisionReference,
        reason: String
    )
    case dependencyLockDigestMismatch(DesignRevisionReference)
    case semanticDependencyGraphDigestMismatch(
        revision: DesignRevisionReference,
        expected: ContentDigest,
        actual: ContentDigest
    )
    case requiredDependencySchemaMissing(
        dependencyID: DesignDependencyID,
        schemaID: DesignSchemaID
    )
    case requiredDependencySchemaMismatch(
        dependencyID: DesignDependencyID,
        schemaID: DesignSchemaID
    )
    case requiredDependencyCapabilityMissing(
        dependencyID: DesignDependencyID,
        capabilityID: DesignCapabilityID
    )
    case requiredDependencyCapabilityMismatch(
        dependencyID: DesignDependencyID,
        capabilityID: DesignCapabilityID
    )
    case dependencyRetentionVerificationUnavailable(
        dependencyID: DesignDependencyID,
        contractIdentity: String
    )
    case dependencyRetentionVerificationFailed(
        dependencyID: DesignDependencyID,
        reason: String
    )
    case dependencyRetentionReceiptMismatch(DesignDependencyID)
    case dependencyInterfaceVerificationUnavailable(DesignDependencyID)
    case dependencyInterfaceVerificationFailed(
        dependencyID: DesignDependencyID,
        reason: String
    )
    case dependencyInterfaceReceiptMismatch(DesignDependencyID)
    case artifactDependencyConstraintUnsupported(DesignDependencyID)
    case artifactDependencyAvailabilityMissing(ArtifactID)
    case artifactDependencyAccessUnavailable(ArtifactID)
    case artifactDependencyAccessFailed(artifactID: ArtifactID, reason: String)
    case artifactDependencyCleanupFailed(
        artifactID: ArtifactID,
        primary: String,
        closeReason: String
    )
    case invalidDependencyGraph(String)
    case invalidResolutionEvidence(String)
    case invalidEditScope(String)
    case provenanceFailed(String)
    case digestFailed(String)
    case resolvedContextMismatch

    public var errorDescription: String? {
        switch self {
        case .sessionClosed:
            "The workspace session is closed."
        case .mountUnavailable(let mountID):
            "The target database mount '\(mountID.rawValue)' is unavailable."
        case .baseRevisionDatabaseMismatch:
            "The exact base revision belongs to another database."
        case .missingAuthorizationGrant(let grant):
            "The target database handle lacks required grant '\(grant.rawValue)'."
        case .snapshotOpenFailed(let error):
            "The exact design snapshot could not be opened: \(error.localizedDescription)"
        case .zeroResolutionBudget(let field):
            "Dependency resolution budget '\(field)' must be greater than zero."
        case .invalidResolutionBudget(let reason):
            "Dependency resolution budget is invalid: \(reason)."
        case .resolutionBudgetExceeded(let resource, let maximum, let actual):
            "Dependency resolution exceeded \(resource) budget \(maximum) with \(actual)."
        case .dependencyMountUnavailable(let databaseID):
            "No available workspace mount provides dependency database '\(databaseID.description)'."
        case .dependencyReadGrantMissing(let mountID):
            "Dependency mount '\(mountID.rawValue)' does not grant exact snapshot reads."
        case .dependencySnapshotOpenFailed(let revision, let error):
            "Dependency revision '\(revision.revisionID.description)' could not be opened: \(error.localizedDescription)"
        case .dependencyCycle(let revision):
            "The exact dependency graph contains a cycle through revision '\(revision.revisionID.description)'."
        case .dependencySchemaBundleMismatch(let revision):
            "Dependency revision '\(revision.revisionID.description)' exposes a schema bundle that does not match its schema root."
        case .dependencyLockInvalid(let revision, let reason):
            "Dependency revision '\(revision.revisionID.description)' has an invalid direct lock: \(reason)"
        case .dependencyLockDigestMismatch(let revision):
            "Dependency revision '\(revision.revisionID.description)' has a direct lock that does not match its dependency root."
        case .semanticDependencyGraphDigestMismatch(let revision, let expected, let actual):
            "Dependency revision '\(revision.revisionID.description)' declares semantic graph \(expected.hexadecimalValue) but resolves to \(actual.hexadecimalValue)."
        case .requiredDependencySchemaMissing(let dependencyID, let schemaID):
            "Dependency '\(dependencyID.rawValue)' requires missing schema '\(schemaID.rawValue)'."
        case .requiredDependencySchemaMismatch(let dependencyID, let schemaID):
            "Dependency '\(dependencyID.rawValue)' requires a different exact schema '\(schemaID.rawValue)'."
        case .requiredDependencyCapabilityMissing(let dependencyID, let capabilityID):
            "Dependency '\(dependencyID.rawValue)' requires missing capability '\(capabilityID.rawValue)'."
        case .requiredDependencyCapabilityMismatch(let dependencyID, let capabilityID):
            "Dependency '\(dependencyID.rawValue)' requires an incompatible capability '\(capabilityID.rawValue)'."
        case .dependencyRetentionVerificationUnavailable(let dependencyID, let contractIdentity):
            "Dependency '\(dependencyID.rawValue)' requires unverified retention contract '\(contractIdentity)'."
        case .dependencyRetentionVerificationFailed(let dependencyID, let reason):
            "Dependency '\(dependencyID.rawValue)' retention verification failed: \(reason)"
        case .dependencyRetentionReceiptMismatch(let dependencyID):
            "Dependency '\(dependencyID.rawValue)' retention receipt does not bind its exact target and contract."
        case .dependencyInterfaceVerificationUnavailable(let dependencyID):
            "Dependency '\(dependencyID.rawValue)' requires a domain interface verifier."
        case .dependencyInterfaceVerificationFailed(let dependencyID, let reason):
            "Dependency '\(dependencyID.rawValue)' interface verification failed: \(reason)"
        case .dependencyInterfaceReceiptMismatch(let dependencyID):
            "Dependency '\(dependencyID.rawValue)' interface receipt does not bind its exact target and interface digest."
        case .artifactDependencyConstraintUnsupported(let dependencyID):
            "Artifact dependency '\(dependencyID.rawValue)' declares database-only schema or capability constraints."
        case .artifactDependencyAvailabilityMissing(let artifactID):
            "Exact artifact dependency '\(artifactID.description)' has no declared workspace availability."
        case .artifactDependencyAccessUnavailable(let artifactID):
            "Exact artifact dependency '\(artifactID.description)' requires an ArtifactAccessing host owner."
        case .artifactDependencyAccessFailed(let artifactID, let reason):
            "Exact artifact dependency '\(artifactID.description)' failed verification: \(reason)"
        case .artifactDependencyCleanupFailed(let artifactID, let primary, let closeReason):
            "Exact artifact dependency '\(artifactID.description)' failed with '\(primary)' and cleanup failed with '\(closeReason)'."
        case .invalidDependencyGraph(let reason):
            "The resolved dependency graph is invalid: \(reason)"
        case .invalidResolutionEvidence(let reason):
            "Dependency resolution evidence is invalid: \(reason)"
        case .invalidEditScope(let reason):
            "The exact design edit scope is invalid: \(reason)"
        case .provenanceFailed(let reason):
            "Dependency resolution provenance could not be built: \(reason)"
        case .digestFailed(let reason):
            "Dependency resolution evidence digest failed: \(reason)"
        case .resolvedContextMismatch:
            "Dependency graph, resolution evidence, and edit scope do not bind the same resolution."
        }
    }
}
