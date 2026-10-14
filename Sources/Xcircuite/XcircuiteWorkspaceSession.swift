import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignDatabaseRuntime
import DesignFlowKernel
import Foundation

public actor XcircuiteWorkspaceSession {
    private enum Lifecycle {
        case open
        case closing
        case closed
    }

    public nonisolated let mountResolutions: [XcircuiteWorkspaceMountResolution]

    private let mountsByID: [XcircuiteDatabaseMountID: XcircuiteDesignDatabaseMount]
    private let providerOrder: [XcircuiteDatabaseProviderProfileID]
    private var providers: [
        XcircuiteDatabaseProviderProfileID: DesignDatabaseRuntimeProvider
    ]
    private var handles: [XcircuiteDatabaseMountID: any DesignDatabaseHandle]
    private let artifactBindings: [FlowArtifactBinding]
    private let artifactAccessor: (any ArtifactAccessing)?
    private let retentionVerifier: (
        any XcircuiteDependencyRetentionVerifying
    )?
    private let interfaceVerifier: (
        any XcircuiteDependencyInterfaceVerifying
    )?
    private var lifecycle: Lifecycle = .open
    private var shutdownWaiters: [
        CheckedContinuation<XcircuiteWorkspaceTermination, Never>
    ] = []

    init(
        mountResolutions: [XcircuiteWorkspaceMountResolution],
        mounts: [XcircuiteDesignDatabaseMount],
        providerOrder: [XcircuiteDatabaseProviderProfileID],
        providers: [
            XcircuiteDatabaseProviderProfileID: DesignDatabaseRuntimeProvider
        ],
        handles: [XcircuiteDatabaseMountID: any DesignDatabaseHandle],
        artifactBindings: [FlowArtifactBinding],
        artifactAccessor: (any ArtifactAccessing)?,
        retentionVerifier: (
            any XcircuiteDependencyRetentionVerifying
        )?,
        interfaceVerifier: (
            any XcircuiteDependencyInterfaceVerifying
        )?
    ) {
        self.mountResolutions = mountResolutions.sorted { $0.mountID < $1.mountID }
        self.mountsByID = Dictionary(
            uniqueKeysWithValues: mounts.map { ($0.mountID, $0) }
        )
        self.providerOrder = providerOrder
        self.providers = providers
        self.handles = handles
        self.artifactBindings = artifactBindings
        self.artifactAccessor = artifactAccessor
        self.retentionVerifier = retentionVerifier
        self.interfaceVerifier = interfaceVerifier
    }

    public func handle(
        for mountID: XcircuiteDatabaseMountID
    ) throws(XcircuiteWorkspaceRuntimeError) -> any DesignDatabaseHandle {
        guard lifecycle == .open else { throw .sessionClosed }
        if let handle = handles[mountID] {
            return handle
        }
        var unavailableFailure: XcircuiteWorkspaceMountFailure?
        for resolution in mountResolutions {
            guard case .unavailable(let candidateID, let failure) = resolution,
                  candidateID == mountID else {
                continue
            }
            unavailableFailure = failure
            break
        }
        let failure = unavailableFailure
            ?? .invalidLocator("The mount is not part of this workspace session.")
        throw .mountUnavailable(mountID: mountID, failure: failure)
    }

    func releaseHandle(databaseID: DesignDatabaseID) throws -> any DesignDatabaseHandle {
        guard lifecycle == .open else { throw XcircuiteWorkspaceRuntimeError.sessionClosed }
        let matches = handles.values.filter { $0.databaseID == databaseID }
        guard matches.count == 1, let handle = matches.first else {
            throw XcircuiteRuntimeError.invalidConfiguration("Release database has no unique authenticated mount.")
        }
        guard handle.authorizationGrants.contains(.read) else {
            throw XcircuiteRuntimeError.invalidConfiguration("Release requires an authenticated read grant.")
        }
        return handle
    }

    func resolveReleaseGraph(rootRevision: DesignRevisionReference,
        budget: XcircuiteDependencyResolutionBudget) async throws
        -> XcircuiteWorkspaceDependencyResolver.Resolution {
        _ = try releaseHandle(databaseID: rootRevision.databaseID)
        let matches = mountsByID.values.filter { $0.expectedDatabaseID == rootRevision.databaseID }
        guard matches.count == 1, let mount = matches.first else {
            throw XcircuiteRuntimeError.invalidConfiguration("Release root has no unique exact mount.")
        }
        guard UInt64(mountsByID.count) <= budget.maximumMountCount else {
            throw XcircuiteWorkspaceEditScopeError.resolutionBudgetExceeded(
                resource: "mountCount", maximum: budget.maximumMountCount, actual: UInt64(mountsByID.count))
        }
        let resolver = XcircuiteWorkspaceDependencyResolver(mountsByID: mountsByID,
            handles: handles, artifactBindings: artifactBindings, artifactAccessor: artifactAccessor,
            retentionVerifier: retentionVerifier, interfaceVerifier: interfaceVerifier,
            budget: budget, retainsSnapshots: true)
        do {
            let resolution = try await resolver.resolve(rootRevision: rootRevision, rootMountID: mount.mountID)
            guard lifecycle == .open else {
                await resolver.closeRetainedSnapshots()
                throw XcircuiteWorkspaceRuntimeError.sessionClosed
            }
            return resolution
        } catch {
            await resolver.closeRetainedSnapshots()
            throw error
        }
    }

    public func shutdown() async -> XcircuiteWorkspaceTermination {
        switch lifecycle {
        case .closed:
            return .alreadyClosed
        case .closing:
            return await withCheckedContinuation { continuation in
                shutdownWaiters.append(continuation)
            }
        case .open:
            lifecycle = .closing
        }
        handles.removeAll(keepingCapacity: false)

        var cleanupFailures: [XcircuiteWorkspaceProviderCleanupFailure] = []
        for profileID in providerOrder.reversed() {
            guard let provider = providers.removeValue(forKey: profileID) else {
                continue
            }
            if case .cleanupFailed(let reason) = await provider.close() {
                cleanupFailures.append(
                    XcircuiteWorkspaceProviderCleanupFailure(
                        providerProfileID: profileID,
                        reason: reason
                    )
                )
            }
        }
        cleanupFailures.sort()
        let result: XcircuiteWorkspaceTermination = cleanupFailures.isEmpty
            ? .closed
            : .cleanupFailed(cleanupFailures)
        lifecycle = .closed
        let waiters = shutdownWaiters
        shutdownWaiters.removeAll(keepingCapacity: false)
        for waiter in waiters { waiter.resume(returning: result) }
        return result
    }

    public func resolveEditContext(
        targetMountID: XcircuiteDatabaseMountID,
        baseRevision: DesignRevisionReference,
        operationID: DesignDatabaseOperationID,
        editBudget: XcircuiteDesignEditBudget,
        resolutionBudget: XcircuiteDependencyResolutionBudget,
        resolvedAt: Date = Date()
    ) async throws(XcircuiteWorkspaceEditScopeError)
        -> XcircuiteResolvedDesignEditContext {
        guard lifecycle == .open else { throw .sessionClosed }
        guard let handle = handles[targetMountID],
              mountsByID[targetMountID] != nil else {
            throw .mountUnavailable(targetMountID)
        }
        guard baseRevision.databaseID == handle.databaseID else {
            throw .baseRevisionDatabaseMismatch
        }
        for grant in [
            DesignDatabaseAuthorizationGrant.read,
            .proposeCandidate,
            .inspectOwnOperationOutcome,
        ] where !handle.authorizationGrants.contains(grant) {
            throw .missingAuthorizationGrant(grant)
        }

        let mountCount = UInt64(mountsByID.count)
        guard mountCount <= resolutionBudget.maximumMountCount else {
            throw .resolutionBudgetExceeded(
                resource: "mountCount",
                maximum: resolutionBudget.maximumMountCount,
                actual: mountCount
            )
        }
        let dependencyResolution = try await XcircuiteWorkspaceDependencyResolver(
            mountsByID: mountsByID,
            handles: handles,
            artifactBindings: artifactBindings,
            artifactAccessor: artifactAccessor,
            retentionVerifier: retentionVerifier,
            interfaceVerifier: interfaceVerifier,
            budget: resolutionBudget
        ).resolve(
            rootRevision: baseRevision,
            rootMountID: targetMountID
        )
        let graph = dependencyResolution.graph

        let records = mountsByID.values.sorted { $0.mountID < $1.mountID }.map {
            mount -> DesignDependencyResolutionEvidence.MountRecord in
            let resolution = mountResolutions.first {
                $0.mountID == mount.mountID
            }
            switch resolution {
            case .mounted:
                guard let mountedHandle = handles[mount.mountID] else {
                    return DesignDependencyResolutionEvidence.MountRecord(
                        mount: mount,
                        outcome: .unavailable(
                            kind: .database,
                            detail: "The mounted handle is no longer available."
                        )
                    )
                }
                return DesignDependencyResolutionEvidence.MountRecord(
                    mount: mount,
                    outcome: .mounted(
                        exactRevisions: dependencyResolution
                            .exactRevisionsByMount[mount.mountID] ?? [],
                        featureCapabilities: mountedHandle.featureCapabilities,
                        effectiveAuthorization: mountedHandle.authorizationGrants
                    )
                )
            case .unavailable(_, let failure):
                let mapped = Self.resolutionFailure(failure)
                return DesignDependencyResolutionEvidence.MountRecord(
                    mount: mount,
                    outcome: .unavailable(
                        kind: mapped.kind,
                        detail: mapped.detail
                    )
                )
            case nil:
                return DesignDependencyResolutionEvidence.MountRecord(
                    mount: mount,
                    outcome: .unavailable(
                        kind: .database,
                        detail: "No mount resolution was retained."
                    )
                )
            }
        }

        let timestamp: ExecutionTimestamp
        let provenance: ExecutionProvenance
        do {
            timestamp = try ExecutionTimestamp(
                secondsSinceUnixEpoch: resolvedAt.timeIntervalSince1970
            )
            provenance = try ExecutionProvenance(
                producer: ProducerIdentity(
                    kind: .library,
                    identifier: "XcircuiteWorkspaceRuntime",
                    version: "1"
                ),
                invocation: .inProcess(
                    entryPoint: "XcircuiteWorkspaceSession.resolveEditContext"
                ),
                inputDesignRevision: baseRevision,
                startedAt: timestamp,
                completedAt: timestamp
            )
        } catch {
            throw .provenanceFailed(String(describing: error))
        }
        let evidence = try DesignDependencyResolutionEvidence(
            semanticGraphDigest: graph.semanticGraphDigest,
            targetMountID: targetMountID,
            authorizationSubjectScopeID: handle.authorizationSubjectScopeID,
            mounts: records,
            artifacts: dependencyResolution.artifactRecords,
            retentions: dependencyResolution.retentionRecords,
            interfaces: dependencyResolution.interfaceRecords,
            retentionVerification: dependencyResolution.retentionRecords
                .contains {
                    if case .verified = $0.outcome { return true }
                    return false
                } ? .verified : .notRequired,
            budget: resolutionBudget,
            accounting: .init(
                mountCount: UInt64(records.count),
                nodeCount: UInt64(graph.nodes.count),
                edgeCount: UInt64(graph.edges.count),
                artifactRecords: dependencyResolution.artifactRecords
            ),
            provenance: provenance
        )
        let evidenceDigest: ContentDigest
        do {
            evidenceDigest = try SHA256ContentDigester().digest(
                data: evidence.canonicalData()
            )
        } catch {
            throw .digestFailed(String(describing: error))
        }
        let scope: XcircuiteDesignEditScope
        do {
            scope = try XcircuiteDesignEditScope(
                targetMountID: targetMountID,
                databaseID: handle.databaseID,
                baseRevision: baseRevision,
                dependencyRootDigest: graph.dependencyRootDigest,
                semanticGraphDigest: graph.semanticGraphDigest,
                resolutionEvidenceDigest: evidenceDigest,
                operationID: operationID,
                budget: editBudget
            )
        } catch {
            throw .invalidEditScope(String(describing: error))
        }
        return try XcircuiteResolvedDesignEditContext(
            dependencyGraph: graph,
            resolutionEvidence: evidence,
            editScope: scope
        )
    }

    private static func resolutionFailure(
        _ failure: XcircuiteWorkspaceMountFailure
    ) -> (
        kind: DesignDependencyResolutionEvidence.FailureKind,
        detail: String
    ) {
        switch failure {
        case .providerProfileUnavailable(let profileID):
            return (
                .providerProfileUnavailable,
                "Provider profile \(profileID.rawValue) is unavailable."
            )
        case .invalidLocator(let detail):
            return (.invalidLocator, detail)
        case .invalidCapabilityContract(let detail):
            return (.invalidCapabilityContract, detail)
        case .database(let error):
            return (.database, error.localizedDescription)
        }
    }
}
