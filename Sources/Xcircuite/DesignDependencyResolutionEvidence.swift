import CircuiteFoundation
import DesignDatabaseCore
import Foundation

/// Location- and authority-dependent evidence for one semantic graph resolution.
public struct DesignDependencyResolutionEvidence:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 4

    public enum FailureKind: String, Codable, Sendable, Hashable {
        case providerProfileUnavailable
        case invalidLocator
        case invalidCapabilityContract
        case database
    }

    public enum MountOutcome: Codable, Sendable, Hashable {
        case mounted(
            exactRevisions: [DesignRevisionReference],
            featureCapabilities: DesignCapabilitySet,
            effectiveAuthorization: DesignDatabaseAuthorizationGrantSet
        )
        case unavailable(kind: FailureKind, detail: String)
    }

    public enum RetentionVerification: String, Codable, Sendable, Hashable {
        case notRequired
        case verified
    }

    public struct MountRecord: Codable, Sendable, Hashable {
        public let mountID: XcircuiteDatabaseMountID
        public let providerProfileID: XcircuiteDatabaseProviderProfileID
        public let availabilityReference: XcircuiteDesignDatabaseAvailabilityReference
        public let expectedDatabaseID: DesignDatabaseID
        public let requestedAuthorization: DesignDatabaseAuthorizationGrantSet
        public let requiredFeatureCapabilities: [DesignCapabilityRequirement]
        public let cachePolicy: XcircuiteDatabaseCachePolicy
        public let outcome: MountOutcome

        public init(
            mount: XcircuiteDesignDatabaseMount,
            outcome: MountOutcome
        ) {
            mountID = mount.mountID
            providerProfileID = mount.providerProfileID
            availabilityReference = mount.availabilityReference
            expectedDatabaseID = mount.expectedDatabaseID
            requestedAuthorization = mount.requestedAuthorization
            requiredFeatureCapabilities = mount.requiredFeatureCapabilities
            cachePolicy = mount.cachePolicy
            self.outcome = outcome
        }
    }

    public struct ResourceAccounting: Codable, Sendable, Hashable {
        public let mountCount: UInt64
        public let nodeCount: UInt64
        public let edgeCount: UInt64
        public let artifactCount: UInt64
        public let artifactByteCount: UInt64
        public let artifactPageCount: UInt64
        public let artifactWorkUnitCount: UInt64
        public let artifactElapsedNanoseconds: UInt64

        public init(
            mountCount: UInt64,
            nodeCount: UInt64,
            edgeCount: UInt64,
            artifactCount: UInt64 = 0,
            artifactByteCount: UInt64 = 0,
            artifactPageCount: UInt64 = 0,
            artifactWorkUnitCount: UInt64 = 0,
            artifactElapsedNanoseconds: UInt64 = 0
        ) {
            self.mountCount = mountCount
            self.nodeCount = nodeCount
            self.edgeCount = edgeCount
            self.artifactCount = artifactCount
            self.artifactByteCount = artifactByteCount
            self.artifactPageCount = artifactPageCount
            self.artifactWorkUnitCount = artifactWorkUnitCount
            self.artifactElapsedNanoseconds = artifactElapsedNanoseconds
        }

        public init(
            mountCount: UInt64,
            nodeCount: UInt64,
            edgeCount: UInt64,
            artifactRecords: [ArtifactRecord]
        ) throws(XcircuiteWorkspaceEditScopeError) {
            var byteCount: UInt64 = 0
            var pageCount: UInt64 = 0
            var workUnitCount: UInt64 = 0
            var elapsedNanoseconds: UInt64 = 0
            for record in artifactRecords {
                byteCount = try Self.add(
                    record.accessReceipt.totalByteCount,
                    to: byteCount
                )
                pageCount = try Self.add(
                    record.accessReceipt.cumulativeWork.pageCount,
                    to: pageCount
                )
                workUnitCount = try Self.add(
                    record.accessReceipt.cumulativeWork.workUnitCount,
                    to: workUnitCount
                )
                elapsedNanoseconds = try Self.add(
                    record.accessReceipt.cumulativeWork.elapsedNanoseconds,
                    to: elapsedNanoseconds
                )
            }
            self.init(
                mountCount: mountCount,
                nodeCount: nodeCount,
                edgeCount: edgeCount,
                artifactCount: UInt64(artifactRecords.count),
                artifactByteCount: byteCount,
                artifactPageCount: pageCount,
                artifactWorkUnitCount: workUnitCount,
                artifactElapsedNanoseconds: elapsedNanoseconds
            )
        }

        private static func add(
            _ value: UInt64,
            to total: UInt64
        ) throws(XcircuiteWorkspaceEditScopeError) -> UInt64 {
            let (result, overflow) = total.addingReportingOverflow(value)
            guard !overflow else {
                throw .invalidResolutionEvidence(
                    "artifact resource accounting overflow"
                )
            }
            return result
        }
    }

    public struct ArtifactRecord: Codable, Sendable, Hashable {
        public let reference: ArtifactReference
        public let availability: ArtifactAvailability
        public let accessReceipt: ArtifactAccessReceipt
        public let terminationReceipt: ArtifactAccessTerminationReceipt

        public init(
            reference: ArtifactReference,
            availability: ArtifactAvailability,
            accessReceipt: ArtifactAccessReceipt,
            terminationReceipt: ArtifactAccessTerminationReceipt
        ) throws(XcircuiteWorkspaceEditScopeError) {
            guard reference.id == availability.artifactID,
                  reference.id == accessReceipt.observedArtifactID,
                  reference.byteCount == accessReceipt.totalByteCount,
                  terminationReceipt.didReachTerminalPage else {
                throw .invalidResolutionEvidence(
                    "artifact availability verification mismatch"
                )
            }
            self.reference = reference
            self.availability = availability
            self.accessReceipt = accessReceipt
            self.terminationReceipt = terminationReceipt
        }
    }

    public enum RetentionOutcome: Codable, Sendable, Hashable {
        case notRequired
        case verified(
            authorityIdentity: String,
            evidenceReference: ArtifactReference
        )
    }

    public struct RetentionRecord: Codable, Sendable, Hashable {
        public let sourceRevision: DesignRevisionReference
        public let dependencyID: DesignDependencyID
        public let target: DesignDependencyTarget
        public let contractIdentity: String
        public let outcome: RetentionOutcome

        public init(
            sourceRevision: DesignRevisionReference,
            dependencyID: DesignDependencyID,
            target: DesignDependencyTarget,
            contractIdentity: String,
            outcome: RetentionOutcome
        ) throws(XcircuiteWorkspaceEditScopeError) {
            guard !contractIdentity.isEmpty else {
                throw .invalidResolutionEvidence(
                    "retention contract identity is empty"
                )
            }
            switch outcome {
            case .notRequired:
                guard contractIdentity == "not-required" else {
                    throw .invalidResolutionEvidence(
                        "required retention contract is unverified"
                    )
                }
            case .verified(let authorityIdentity, let evidenceReference):
                guard contractIdentity != "not-required",
                      !authorityIdentity.isEmpty,
                      authorityIdentity.utf8.count <= 512,
                      evidenceReference.digest.algorithm == .sha256,
                      evidenceReference.descriptor.kind == .evidence else {
                    throw .invalidResolutionEvidence(
                        "retention verification receipt is invalid"
                    )
                }
            }
            self.sourceRevision = sourceRevision
            self.dependencyID = dependencyID
            self.target = target
            self.contractIdentity = contractIdentity
            self.outcome = outcome
        }
    }

    public struct InterfaceRecord: Codable, Sendable, Hashable {
        public let sourceRevision: DesignRevisionReference
        public let dependencyID: DesignDependencyID
        public let target: DesignDependencyTarget
        public let interfaceDigest: ContentDigest
        public let verifierIdentity: String
        public let evidenceReference: ArtifactReference

        public init(
            sourceRevision: DesignRevisionReference,
            dependencyID: DesignDependencyID,
            target: DesignDependencyTarget,
            interfaceDigest: ContentDigest,
            verifierIdentity: String,
            evidenceReference: ArtifactReference
        ) throws(XcircuiteWorkspaceEditScopeError) {
            guard interfaceDigest.algorithm == .sha256,
                  !verifierIdentity.isEmpty,
                  verifierIdentity.utf8.count <= 512,
                  evidenceReference.digest.algorithm == .sha256,
                  evidenceReference.descriptor.kind == .evidence else {
                throw .invalidResolutionEvidence(
                    "dependency interface verification receipt is invalid"
                )
            }
            self.sourceRevision = sourceRevision
            self.dependencyID = dependencyID
            self.target = target
            self.interfaceDigest = interfaceDigest
            self.verifierIdentity = verifierIdentity
            self.evidenceReference = evidenceReference
        }
    }

    public let schemaVersion: Int
    public let semanticGraphDigest: ContentDigest
    public let targetMountID: XcircuiteDatabaseMountID
    public let authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID
    public let mounts: [MountRecord]
    public let artifacts: [ArtifactRecord]
    public let retentions: [RetentionRecord]
    public let interfaces: [InterfaceRecord]
    public let retentionVerification: RetentionVerification
    public let budget: XcircuiteDependencyResolutionBudget
    public let accounting: ResourceAccounting
    public let provenance: ExecutionProvenance

    public init(
        semanticGraphDigest: ContentDigest,
        targetMountID: XcircuiteDatabaseMountID,
        authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID,
        mounts: [MountRecord],
        artifacts: [ArtifactRecord] = [],
        retentions: [RetentionRecord] = [],
        interfaces: [InterfaceRecord] = [],
        retentionVerification: RetentionVerification,
        budget: XcircuiteDependencyResolutionBudget,
        accounting: ResourceAccounting,
        provenance: ExecutionProvenance
    ) throws(XcircuiteWorkspaceEditScopeError) {
        guard semanticGraphDigest.algorithm == .sha256 else {
            throw .invalidResolutionEvidence("semanticGraphDigest")
        }
        var mountIDs = Set<XcircuiteDatabaseMountID>()
        for mount in mounts {
            guard mountIDs.insert(mount.mountID).inserted else {
                throw .invalidResolutionEvidence("duplicate mount identity")
            }
            switch mount.outcome {
            case .mounted(let revisions, _, _):
                guard revisions == Array(Set(revisions)).sorted(by: {
                    ($0.databaseID.description, $0.revisionID.description)
                        < ($1.databaseID.description, $1.revisionID.description)
                }), revisions.allSatisfy({
                    $0.databaseID == mount.expectedDatabaseID
                }) else {
                    throw .invalidResolutionEvidence(
                        "mounted exact revisions are not canonical"
                    )
                }
            case .unavailable(_, let detail):
                guard !detail.isEmpty, detail.utf8.count <= 4_096 else {
                    throw .invalidResolutionEvidence(
                        "invalid unavailable mount detail"
                    )
                }
            }
        }
        guard let provenanceRevision = provenance.inputDesignRevision,
              let target = mounts.first(where: { $0.mountID == targetMountID }),
              case .mounted(let targetRevisions, _, _) = target.outcome,
              targetRevisions.contains(provenanceRevision) else {
            throw .invalidResolutionEvidence("target mount is not mounted")
        }
        guard accounting.mountCount == UInt64(mounts.count) else {
            throw .invalidResolutionEvidence("mount accounting mismatch")
        }
        guard accounting.artifactCount == UInt64(artifacts.count),
              Set(artifacts.map(\.reference.id)).count == artifacts.count else {
            throw .invalidResolutionEvidence("artifact accounting mismatch")
        }
        let observedArtifactAccounting = try ResourceAccounting(
            mountCount: accounting.mountCount,
            nodeCount: accounting.nodeCount,
            edgeCount: accounting.edgeCount,
            artifactRecords: artifacts
        )
        guard accounting == observedArtifactAccounting else {
            throw .invalidResolutionEvidence(
                "artifact resource accounting mismatch"
            )
        }
        let retentionKeys = retentions.map {
            $0.sourceRevision.databaseID.description
                + ":" + $0.sourceRevision.revisionID.description
                + ":" + $0.dependencyID.rawValue
        }
        guard Set(retentionKeys).count == retentionKeys.count,
              UInt64(retentions.count) == accounting.edgeCount else {
            throw .invalidResolutionEvidence("retention accounting mismatch")
        }
        let interfaceKeys = interfaces.map {
            $0.sourceRevision.databaseID.description
                + ":" + $0.sourceRevision.revisionID.description
                + ":" + $0.dependencyID.rawValue
        }
        guard Set(interfaceKeys).count == interfaceKeys.count,
              UInt64(interfaces.count) == accounting.edgeCount else {
            throw .invalidResolutionEvidence("interface accounting mismatch")
        }
        let hasVerifiedRetention = retentions.contains {
            if case .verified = $0.outcome { return true }
            return false
        }
        guard retentionVerification
                == (hasVerifiedRetention ? .verified : .notRequired) else {
            throw .invalidResolutionEvidence("retention summary mismatch")
        }
        guard accounting.nodeCount > 0 else {
            throw .invalidResolutionEvidence("dependency graph is empty")
        }
        guard accounting.mountCount <= budget.maximumMountCount,
              accounting.nodeCount <= budget.maximumNodeCount,
              accounting.edgeCount <= budget.maximumEdgeCount,
              accounting.artifactByteCount
                <= budget.maximumArtifactTotalByteCount,
              accounting.artifactPageCount <= budget.maximumArtifactPageCount,
              accounting.artifactWorkUnitCount
                <= budget.maximumArtifactWorkUnitCount,
              accounting.artifactElapsedNanoseconds
                <= budget.maximumArtifactDurationNanoseconds else {
            throw .invalidResolutionEvidence("resource budget exceeded")
        }
        self.schemaVersion = Self.currentSchemaVersion
        self.semanticGraphDigest = semanticGraphDigest
        self.targetMountID = targetMountID
        self.authorizationSubjectScopeID = authorizationSubjectScopeID
        self.mounts = mounts.sorted { $0.mountID < $1.mountID }
        self.artifacts = artifacts.sorted {
            $0.reference.id.description < $1.reference.id.description
        }
        self.retentions = retentions.sorted {
            (
                $0.sourceRevision.databaseID.description,
                $0.sourceRevision.revisionID.description,
                $0.dependencyID.rawValue
            ) < (
                $1.sourceRevision.databaseID.description,
                $1.sourceRevision.revisionID.description,
                $1.dependencyID.rawValue
            )
        }
        self.interfaces = interfaces.sorted {
            (
                $0.sourceRevision.databaseID.description,
                $0.sourceRevision.revisionID.description,
                $0.dependencyID.rawValue
            ) < (
                $1.sourceRevision.databaseID.description,
                $1.sourceRevision.revisionID.description,
                $1.dependencyID.rawValue
            )
        }
        self.retentionVerification = retentionVerification
        self.budget = budget
        self.accounting = accounting
        self.provenance = provenance
    }

    public func canonicalData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}
