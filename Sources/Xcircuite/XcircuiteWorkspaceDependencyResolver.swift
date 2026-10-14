import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel

package actor XcircuiteWorkspaceDependencyResolver {
    package struct Resolution: Sendable {
        package let graph: ResolvedDesignDependencyGraph
        package let exactRevisionsByMount: [
            XcircuiteDatabaseMountID: [DesignRevisionReference]
        ]
        package let artifactRecords: [
            DesignDependencyResolutionEvidence.ArtifactRecord
        ]
        package let retentionRecords: [
            DesignDependencyResolutionEvidence.RetentionRecord
        ]
        package let interfaceRecords: [
            DesignDependencyResolutionEvidence.InterfaceRecord
        ]
        package let semanticIdentity: DesignSemanticDependencyGraphIdentity
        package let retainedSnapshots: [any DesignReadSnapshot]
    }

    private enum VisitState {
        case visiting
        case visited
    }

    private struct SnapshotFacts: Sendable {
        let stateDigest: ContentDigest
        let designSchemaBundle: DesignSchemaBundle
        let designSchemaBundleDigest: ContentDigest
        let directDependencyLock: DesignDependencyLock
        let dependencyRootDigest: ContentDigest
        let semanticGraphDigest: ContentDigest
    }

    private struct ResolvedRevision: Sendable {
        let facts: SnapshotFacts
        let semanticIdentity: DesignSemanticDependencyGraphIdentity
    }

    private let mountsByID: [
        XcircuiteDatabaseMountID: XcircuiteDesignDatabaseMount
    ]
    private let handles: [
        XcircuiteDatabaseMountID: any DesignDatabaseHandle
    ]
    private let mountIDByDatabaseID: [DesignDatabaseID: XcircuiteDatabaseMountID]
    private let artifactBindings: [FlowArtifactBinding]
    private let artifactAccessor: (any ArtifactAccessing)?
    private let retentionVerifier: (
        any XcircuiteDependencyRetentionVerifying
    )?
    private let interfaceVerifier: (
        any XcircuiteDependencyInterfaceVerifying
    )?
    private let budget: XcircuiteDependencyResolutionBudget
    private let retainsSnapshots: Bool
    private var retainedSnapshots: [any DesignReadSnapshot] = []

    private var visitState: [DesignRevisionReference: VisitState] = [:]
    private var resolvedByRevision: [
        DesignRevisionReference: ResolvedRevision
    ] = [:]
    private var nodesByID: [String: ResolvedDesignDependencyGraph.Node] = [:]
    private var edges: [ResolvedDesignDependencyGraph.Edge] = []
    private var exactRevisionsByMount: [
        XcircuiteDatabaseMountID: Set<DesignRevisionReference>
    ] = [:]
    private var artifactRecordsByID: [
        ArtifactID: DesignDependencyResolutionEvidence.ArtifactRecord
    ] = [:]
    private var retentionRecordsByKey: [
        String: DesignDependencyResolutionEvidence.RetentionRecord
    ] = [:]
    private var interfaceRecordsByKey: [
        String: DesignDependencyResolutionEvidence.InterfaceRecord
    ] = [:]
    private var artifactByteCount: UInt64 = 0
    private var artifactPageCount: UInt64 = 0
    private var artifactWorkUnitCount: UInt64 = 0
    private var artifactElapsedNanoseconds: UInt64 = 0

    package init(
        mountsByID: [
            XcircuiteDatabaseMountID: XcircuiteDesignDatabaseMount
        ],
        handles: [XcircuiteDatabaseMountID: any DesignDatabaseHandle],
        artifactBindings: [FlowArtifactBinding] = [],
        artifactAccessor: (any ArtifactAccessing)? = nil,
        retentionVerifier: (
            any XcircuiteDependencyRetentionVerifying
        )? = nil,
        interfaceVerifier: (
            any XcircuiteDependencyInterfaceVerifying
        )? = nil,
        budget: XcircuiteDependencyResolutionBudget,
        retainsSnapshots: Bool = false
    ) {
        self.mountsByID = mountsByID
        self.handles = handles
        self.artifactBindings = artifactBindings
        self.artifactAccessor = artifactAccessor
        self.retentionVerifier = retentionVerifier
        self.interfaceVerifier = interfaceVerifier
        self.mountIDByDatabaseID = Dictionary(
            uniqueKeysWithValues: mountsByID.values.map {
                ($0.expectedDatabaseID, $0.mountID)
            }
        )
        self.budget = budget
        self.retainsSnapshots = retainsSnapshots
    }

    package func resolve(
        rootRevision: DesignRevisionReference,
        rootMountID: XcircuiteDatabaseMountID
    ) async throws(XcircuiteWorkspaceEditScopeError) -> Resolution {
        guard mountIDByDatabaseID[rootRevision.databaseID] == rootMountID else {
            throw .baseRevisionDatabaseMismatch
        }
        let rootNodeID = Self.databaseNodeID(rootRevision)
        let rootResolution = try await visit(
            rootRevision,
            nodeSemanticRole: "root-design"
        )
        let graph: ResolvedDesignDependencyGraph
        do {
            graph = try ResolvedDesignDependencyGraph(
                rootRevision: rootRevision,
                rootNodeID: rootNodeID,
                dependencyRootDigest: rootResolution.facts.dependencyRootDigest,
                semanticGraphDigest: rootResolution.facts.semanticGraphDigest,
                nodes: Array(nodesByID.values),
                edges: edges
            )
        } catch {
            throw .invalidDependencyGraph(String(describing: error))
        }
        let revisions = exactRevisionsByMount.mapValues {
            $0.sorted(by: Self.revisionOrder)
        }
        return Resolution(
            graph: graph,
            exactRevisionsByMount: revisions,
            artifactRecords: artifactRecordsByID.values.sorted {
                $0.reference.id.description < $1.reference.id.description
            },
            retentionRecords: retentionRecordsByKey.values.sorted {
                (
                    $0.sourceRevision.databaseID.description,
                    $0.sourceRevision.revisionID.description,
                    $0.dependencyID.rawValue
                ) < (
                    $1.sourceRevision.databaseID.description,
                    $1.sourceRevision.revisionID.description,
                    $1.dependencyID.rawValue
                )
            },
            interfaceRecords: interfaceRecordsByKey.values.sorted {
                (
                    $0.sourceRevision.databaseID.description,
                    $0.sourceRevision.revisionID.description,
                    $0.dependencyID.rawValue
                ) < (
                    $1.sourceRevision.databaseID.description,
                    $1.sourceRevision.revisionID.description,
                    $1.dependencyID.rawValue
                )
            },
            semanticIdentity: rootResolution.semanticIdentity,
            retainedSnapshots: retainedSnapshots
        )
    }

    package func closeRetainedSnapshots() async {
        let snapshots = retainedSnapshots
        retainedSnapshots.removeAll()
        for snapshot in snapshots { _ = await snapshot.close() }
    }

    private func visit(
        _ revision: DesignRevisionReference,
        nodeSemanticRole: String
    ) async throws(XcircuiteWorkspaceEditScopeError) -> ResolvedRevision {
        switch visitState[revision] {
        case .visiting:
            throw .dependencyCycle(revision)
        case .visited:
            guard let resolved = resolvedByRevision[revision] else {
                throw .invalidDependencyGraph(
                    "A visited dependency revision has no retained snapshot facts."
                )
            }
            return resolved
        case nil:
            break
        }

        guard let mountID = mountIDByDatabaseID[revision.databaseID],
              mountsByID[mountID] != nil,
              let handle = handles[mountID] else {
            throw .dependencyMountUnavailable(revision.databaseID)
        }
        guard handle.authorizationGrants.contains(.read) else {
            throw .dependencyReadGrantMissing(mountID)
        }

        visitState[revision] = .visiting
        let facts = try await snapshotFacts(at: revision, using: handle)
        exactRevisionsByMount[mountID, default: []].insert(revision)
        let node: ResolvedDesignDependencyGraph.Node
        do {
            node = try ResolvedDesignDependencyGraph.Node(
                nodeID: Self.databaseNodeID(revision),
                semanticRole: nodeSemanticRole,
                target: .databaseRevision(
                    revision: revision,
                    stateDigest: facts.stateDigest,
                    designSchemaBundleDigest: facts.designSchemaBundleDigest
                )
            )
        } catch {
            throw .invalidDependencyGraph(String(describing: error))
        }
        try addNode(node)

        var semanticNodes: [DesignSemanticDependencyGraphIdentity.Node] = []
        var semanticEdges: [DesignSemanticDependencyGraphIdentity.Edge] = []

        for entry in facts.directDependencyLock.entries {
            guard UInt64(edges.count) < budget.maximumEdgeCount else {
                throw .resolutionBudgetExceeded(
                    resource: "edgeCount",
                    maximum: budget.maximumEdgeCount,
                    actual: UInt64(edges.count) + 1
                )
            }
            let retentionRecord = try await verifyRetention(
                entry,
                sourceRevision: revision
            )
            retentionRecordsByKey[
                Self.retentionKey(
                    sourceRevision: revision,
                    dependencyID: entry.dependencyID
                )
            ] = retentionRecord
            switch entry.target {
            case .databaseRevision(let targetRevision):
                let targetResolution = try await visit(
                    targetRevision,
                    nodeSemanticRole: "database-dependency"
                )
                try validate(entry, against: targetResolution.facts)
                let interfaceRecord = try await verifyDatabaseInterface(
                    entry,
                    sourceRevision: revision,
                    targetRevision: targetRevision
                )
                interfaceRecordsByKey[
                    Self.retentionKey(
                        sourceRevision: revision,
                        dependencyID: entry.dependencyID
                    )
                ] = interfaceRecord
                let targetIdentityNode: DesignSemanticDependencyGraphIdentity.Node
                do {
                    targetIdentityNode = try DesignSemanticDependencyGraphIdentity.Node(
                        target: .databaseRevision(targetRevision),
                        stateDigest: targetResolution.facts.stateDigest,
                        designSchemaBundleDigest: targetResolution.facts
                            .designSchemaBundleDigest
                    )
                } catch {
                    throw .invalidDependencyGraph(String(describing: error))
                }
                semanticNodes.append(targetIdentityNode)
                semanticNodes.append(
                    contentsOf: targetResolution.semanticIdentity.nodes
                )
                semanticEdges.append(
                    DesignSemanticDependencyGraphIdentity.Edge(
                        source: .root,
                        dependency: entry
                    )
                )
                semanticEdges.append(
                    contentsOf: targetResolution.semanticIdentity.edges.map {
                        edge in
                        let source: DesignSemanticDependencyGraphIdentity.Source
                        switch edge.source {
                        case .root:
                            source = .databaseRevision(targetRevision)
                        case .databaseRevision:
                            source = edge.source
                        }
                        return DesignSemanticDependencyGraphIdentity.Edge(
                            source: source,
                            dependency: edge.dependency
                        )
                    }
                )
                do {
                    edges.append(
                        try ResolvedDesignDependencyGraph.Edge(
                            dependencyID: entry.dependencyID,
                            sourceNodeID: Self.databaseNodeID(revision),
                            targetNodeID: Self.databaseNodeID(targetRevision),
                            semanticRole: entry.semanticRole,
                            interfaceDigest: entry.interfaceDigest,
                            requiredSchemas: entry.requiredSchemas,
                            requiredCapabilities: entry.requiredCapabilities,
                            retentionContractIdentity: entry
                                .retentionContractIdentity
                        )
                    )
                } catch {
                    throw .invalidDependencyGraph(String(describing: error))
                }
            case .artifactContent(let artifactID):
                guard entry.requiredSchemas.isEmpty,
                      entry.requiredCapabilities.isEmpty else {
                    throw .artifactDependencyConstraintUnsupported(
                        entry.dependencyID
                    )
                }
                let artifactRecord = try await verifyArtifact(artifactID)
                artifactRecordsByID[artifactID] = artifactRecord
                let interfaceRecord = try await verifyArtifactInterface(
                    entry,
                    sourceRevision: revision,
                    artifactRecord: artifactRecord
                )
                interfaceRecordsByKey[
                    Self.retentionKey(
                        sourceRevision: revision,
                        dependencyID: entry.dependencyID
                    )
                ] = interfaceRecord
                let artifactNode: ResolvedDesignDependencyGraph.Node
                let semanticNode: DesignSemanticDependencyGraphIdentity.Node
                do {
                    artifactNode = try ResolvedDesignDependencyGraph.Node(
                        nodeID: Self.artifactNodeID(artifactID),
                        semanticRole: "artifact-dependency",
                        target: .artifact(artifactID)
                    )
                    semanticNode = try DesignSemanticDependencyGraphIdentity.Node(
                        target: .artifactContent(artifactID)
                    )
                    edges.append(
                        try ResolvedDesignDependencyGraph.Edge(
                            dependencyID: entry.dependencyID,
                            sourceNodeID: Self.databaseNodeID(revision),
                            targetNodeID: Self.artifactNodeID(artifactID),
                            semanticRole: entry.semanticRole,
                            interfaceDigest: entry.interfaceDigest,
                            requiredSchemas: [],
                            requiredCapabilities: [],
                            retentionContractIdentity: entry
                                .retentionContractIdentity
                        )
                    )
                } catch {
                    throw .invalidDependencyGraph(String(describing: error))
                }
                try addNode(artifactNode)
                semanticNodes.append(semanticNode)
                semanticEdges.append(
                    DesignSemanticDependencyGraphIdentity.Edge(
                        source: .root,
                        dependency: entry
                    )
                )
            }
        }

        let semanticIdentity: DesignSemanticDependencyGraphIdentity
        let canonicalSemanticDigest: ContentDigest
        do {
            semanticIdentity = try DesignSemanticDependencyGraphIdentity(
                nodes: semanticNodes,
                edges: semanticEdges
            )
            canonicalSemanticDigest = try DesignSemanticDependencyGraphDigest.root(
                semanticIdentity,
                using: SHA256ContentDigester()
            )
        } catch {
            throw .invalidDependencyGraph(String(describing: error))
        }
        guard canonicalSemanticDigest == facts.semanticGraphDigest else {
            throw .semanticDependencyGraphDigestMismatch(
                revision: revision,
                expected: facts.semanticGraphDigest,
                actual: canonicalSemanticDigest
            )
        }
        let resolved = ResolvedRevision(
            facts: facts,
            semanticIdentity: semanticIdentity
        )
        resolvedByRevision[revision] = resolved
        visitState[revision] = .visited
        return resolved
    }

    private func snapshotFacts(
        at revision: DesignRevisionReference,
        using handle: any DesignDatabaseHandle
    ) async throws(XcircuiteWorkspaceEditScopeError) -> SnapshotFacts {
        let snapshot: any DesignReadSnapshot
        do {
            snapshot = try await handle.openSnapshot(at: revision)
        } catch let error {
            throw .dependencySnapshotOpenFailed(
                revision: revision,
                error: error
            )
        }
        let facts = SnapshotFacts(
            stateDigest: snapshot.stateDigest,
            designSchemaBundle: snapshot.designSchemaBundle,
            designSchemaBundleDigest: snapshot.designSchemaBundleDigest,
            directDependencyLock: snapshot.directDependencyLock,
            dependencyRootDigest: snapshot.dependencyRootDigest,
            semanticGraphDigest: snapshot.semanticDependencyGraphDigest
        )
        if retainsSnapshots {
            retainedSnapshots.append(snapshot)
        } else {
            _ = await snapshot.close()
        }

        guard facts.designSchemaBundle.rootDigest
                == facts.designSchemaBundleDigest else {
            throw .dependencySchemaBundleMismatch(revision)
        }
        let canonicalRoot: ContentDigest
        do {
            canonicalRoot = try DesignDependencyLockDigest.root(
                facts.directDependencyLock,
                using: SHA256ContentDigester()
            )
        } catch let error {
            throw .dependencyLockInvalid(
                revision: revision,
                reason: error.localizedDescription
            )
        }
        guard canonicalRoot == facts.dependencyRootDigest else {
            throw .dependencyLockDigestMismatch(revision)
        }
        return facts
    }

    private func addNode(
        _ node: ResolvedDesignDependencyGraph.Node
    ) throws(XcircuiteWorkspaceEditScopeError) {
        if let existing = nodesByID[node.nodeID] {
            guard existing.target == node.target else {
                throw .invalidDependencyGraph(
                    "A dependency node identity maps to conflicting targets."
                )
            }
            return
        }
        guard UInt64(nodesByID.count) < budget.maximumNodeCount else {
            throw .resolutionBudgetExceeded(
                resource: "nodeCount",
                maximum: budget.maximumNodeCount,
                actual: UInt64(nodesByID.count) + 1
            )
        }
        nodesByID[node.nodeID] = node
    }

    private func validate(
        _ entry: DesignDependencyLockEntry,
        against facts: SnapshotFacts
    ) throws(XcircuiteWorkspaceEditScopeError) {
        let membersByID = Dictionary(
            uniqueKeysWithValues: facts.designSchemaBundle.members.map {
                ($0.schemaID, $0)
            }
        )
        for required in entry.requiredSchemas {
            guard let offered = membersByID[required.schemaID] else {
                throw .requiredDependencySchemaMissing(
                    dependencyID: entry.dependencyID,
                    schemaID: required.schemaID
                )
            }
            guard offered == required else {
                throw .requiredDependencySchemaMismatch(
                    dependencyID: entry.dependencyID,
                    schemaID: required.schemaID
                )
            }
        }

        guard case .databaseRevision(let revision) = entry.target,
              let mountID = mountIDByDatabaseID[revision.databaseID],
              let handle = handles[mountID] else {
            throw .invalidDependencyGraph(
                "A database dependency lost its mounted handle during validation."
            )
        }
        let capabilitiesByID = Dictionary(
            uniqueKeysWithValues: handle.featureCapabilities.descriptors.map {
                ($0.capabilityID, $0)
            }
        )
        for required in entry.requiredCapabilities {
            guard let offered = capabilitiesByID[required.capabilityID] else {
                throw .requiredDependencyCapabilityMissing(
                    dependencyID: entry.dependencyID,
                    capabilityID: required.capabilityID
                )
            }
            guard offered.versions.intersection(with: required.versions) != nil else {
                throw .requiredDependencyCapabilityMismatch(
                    dependencyID: entry.dependencyID,
                    capabilityID: required.capabilityID
                )
            }
        }
    }

    private func verifyArtifact(
        _ artifactID: ArtifactID
    ) async throws(XcircuiteWorkspaceEditScopeError)
        -> DesignDependencyResolutionEvidence.ArtifactRecord {
        if let existing = artifactRecordsByID[artifactID] {
            return existing
        }
        guard let binding = artifactBindings.first(where: {
            $0.reference.id == artifactID
        }) else {
            throw .artifactDependencyAvailabilityMissing(artifactID)
        }
        guard let artifactAccessor else {
            throw .artifactDependencyAccessUnavailable(artifactID)
        }
        let accessBudget: ArtifactAccessBudget
        let intent: ArtifactAccessIntent
        do {
            let remainingByteCount = try remainingArtifactBudget(
                maximum: budget.maximumArtifactTotalByteCount,
                consumed: artifactByteCount,
                resource: "artifactTotalByteCount"
            )
            guard artifactID.byteCount <= remainingByteCount else {
                throw XcircuiteWorkspaceEditScopeError.resolutionBudgetExceeded(
                    resource: "artifactTotalByteCount",
                    maximum: budget.maximumArtifactTotalByteCount,
                    actual: saturatedSum(artifactByteCount, artifactID.byteCount)
                )
            }
            let remainingPageCount = try remainingArtifactBudget(
                maximum: budget.maximumArtifactPageCount,
                consumed: artifactPageCount,
                resource: "artifactPageCount"
            )
            let remainingWorkUnitCount = try remainingArtifactBudget(
                maximum: budget.maximumArtifactWorkUnitCount,
                consumed: artifactWorkUnitCount,
                resource: "artifactWorkUnitCount"
            )
            let remainingDuration = try remainingArtifactBudget(
                maximum: budget.maximumArtifactDurationNanoseconds,
                consumed: artifactElapsedNanoseconds,
                resource: "artifactElapsedNanoseconds"
            )
            guard remainingPageCount > 0 else {
                throw XcircuiteWorkspaceEditScopeError.resolutionBudgetExceeded(
                    resource: "artifactPageCount",
                    maximum: budget.maximumArtifactPageCount,
                    actual: saturatedSum(artifactPageCount, 1)
                )
            }
            guard remainingWorkUnitCount > 0 else {
                throw XcircuiteWorkspaceEditScopeError.resolutionBudgetExceeded(
                    resource: "artifactWorkUnitCount",
                    maximum: budget.maximumArtifactWorkUnitCount,
                    actual: saturatedSum(artifactWorkUnitCount, 1)
                )
            }
            guard remainingDuration > 0 else {
                throw XcircuiteWorkspaceEditScopeError.resolutionBudgetExceeded(
                    resource: "artifactElapsedNanoseconds",
                    maximum: budget.maximumArtifactDurationNanoseconds,
                    actual: saturatedSum(artifactElapsedNanoseconds, 1)
                )
            }
            let sessionByteLimit = max(remainingByteCount, 1)
            accessBudget = try ArtifactAccessBudget(
                maximumPageByteCount: min(
                    budget.maximumArtifactPageByteCount,
                    sessionByteLimit
                ),
                maximumTotalByteCount: sessionByteLimit,
                maximumPageCount: remainingPageCount,
                maximumWorkUnitCount: remainingWorkUnitCount,
                maximumDurationNanoseconds: remainingDuration
            )
            intent = try ArtifactAccessIntent(
                expectedReference: binding.reference,
                availability: binding.availability,
                operation: .verify,
                budget: accessBudget
            )
        } catch let error as XcircuiteWorkspaceEditScopeError {
            throw error
        } catch {
            throw .artifactDependencyAccessFailed(
                artifactID: artifactID,
                reason: String(describing: error)
            )
        }
        let session: any ArtifactReadSession
        do {
            session = try await artifactAccessor.open(intent)
        } catch let error {
            throw .artifactDependencyAccessFailed(
                artifactID: artifactID,
                reason: String(describing: error)
            )
        }

        do {
            var offset: UInt64 = 0
            var finalReceipt: ArtifactAccessReceipt?
            while finalReceipt == nil {
                let page = try await session.readPage(
                    ArtifactReadPageRequest(
                        offset: offset,
                        maximumByteCount: accessBudget.maximumPageByteCount
                    )
                )
                switch page.completion {
                case .more:
                    guard page.cumulativeByteCount > offset else {
                        throw ArtifactAccessError.readFailed(
                            reason: "A nonterminal artifact page made no progress."
                        )
                    }
                case .complete:
                    finalReceipt = page.finalReceipt
                }
                offset = page.cumulativeByteCount
            }
            let termination = await session.close()
            let terminationReceipt = try await termination.wait()
            guard let finalReceipt else {
                throw ArtifactAccessError.readFailed(
                    reason: "Artifact verification completed without a receipt."
                )
            }
            let record = try DesignDependencyResolutionEvidence.ArtifactRecord(
                reference: binding.reference,
                availability: binding.availability,
                accessReceipt: finalReceipt,
                terminationReceipt: terminationReceipt
            )
            try consumeArtifactBudget(record.accessReceipt)
            return record
        } catch let primary {
            let termination = await session.close()
            do {
                _ = try await termination.wait()
            } catch let closeError {
                throw .artifactDependencyCleanupFailed(
                    artifactID: artifactID,
                    primary: String(describing: primary),
                    closeReason: String(describing: closeError)
                )
            }
            if let workspaceError = primary as? XcircuiteWorkspaceEditScopeError {
                throw workspaceError
            }
            throw .artifactDependencyAccessFailed(
                artifactID: artifactID,
                reason: String(describing: primary)
            )
        }
    }

    private func remainingArtifactBudget(
        maximum: UInt64,
        consumed: UInt64,
        resource: String
    ) throws(XcircuiteWorkspaceEditScopeError) -> UInt64 {
        guard consumed <= maximum else {
            throw .resolutionBudgetExceeded(
                resource: resource,
                maximum: maximum,
                actual: consumed
            )
        }
        return maximum - consumed
    }

    private func consumeArtifactBudget(
        _ receipt: ArtifactAccessReceipt
    ) throws(XcircuiteWorkspaceEditScopeError) {
        let nextByteCount = try consumeArtifactBudget(
            receipt.totalByteCount,
            consumed: artifactByteCount,
            maximum: budget.maximumArtifactTotalByteCount,
            resource: "artifactTotalByteCount"
        )
        let nextPageCount = try consumeArtifactBudget(
            receipt.cumulativeWork.pageCount,
            consumed: artifactPageCount,
            maximum: budget.maximumArtifactPageCount,
            resource: "artifactPageCount"
        )
        let nextWorkUnitCount = try consumeArtifactBudget(
            receipt.cumulativeWork.workUnitCount,
            consumed: artifactWorkUnitCount,
            maximum: budget.maximumArtifactWorkUnitCount,
            resource: "artifactWorkUnitCount"
        )
        let nextElapsedNanoseconds = try consumeArtifactBudget(
            receipt.cumulativeWork.elapsedNanoseconds,
            consumed: artifactElapsedNanoseconds,
            maximum: budget.maximumArtifactDurationNanoseconds,
            resource: "artifactElapsedNanoseconds"
        )
        artifactByteCount = nextByteCount
        artifactPageCount = nextPageCount
        artifactWorkUnitCount = nextWorkUnitCount
        artifactElapsedNanoseconds = nextElapsedNanoseconds
    }

    private func consumeArtifactBudget(
        _ value: UInt64,
        consumed: UInt64,
        maximum: UInt64,
        resource: String
    ) throws(XcircuiteWorkspaceEditScopeError) -> UInt64 {
        let actual = saturatedSum(consumed, value)
        guard actual <= maximum else {
            throw .resolutionBudgetExceeded(
                resource: resource,
                maximum: maximum,
                actual: actual
            )
        }
        return actual
    }

    private func saturatedSum(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
        let (result, overflow) = lhs.addingReportingOverflow(rhs)
        return overflow ? UInt64.max : result
    }

    private func verifyRetention(
        _ entry: DesignDependencyLockEntry,
        sourceRevision: DesignRevisionReference
    ) async throws(XcircuiteWorkspaceEditScopeError)
        -> DesignDependencyResolutionEvidence.RetentionRecord {
        if entry.retentionContractIdentity == "not-required" {
            return try DesignDependencyResolutionEvidence.RetentionRecord(
                sourceRevision: sourceRevision,
                dependencyID: entry.dependencyID,
                target: entry.target,
                contractIdentity: entry.retentionContractIdentity,
                outcome: .notRequired
            )
        }
        guard let retentionVerifier else {
            throw .dependencyRetentionVerificationUnavailable(
                dependencyID: entry.dependencyID,
                contractIdentity: entry.retentionContractIdentity
            )
        }
        let request = XcircuiteDependencyRetentionVerificationRequest(
            sourceRevision: sourceRevision,
            dependencyID: entry.dependencyID,
            target: entry.target,
            contractIdentity: entry.retentionContractIdentity
        )
        let receipt: XcircuiteDependencyRetentionVerificationReceipt
        do {
            receipt = try await retentionVerifier.verify(request)
        } catch {
            throw .dependencyRetentionVerificationFailed(
                dependencyID: entry.dependencyID,
                reason: String(describing: error)
            )
        }
        guard receipt.target == entry.target,
              receipt.contractIdentity == entry.retentionContractIdentity else {
            throw .dependencyRetentionReceiptMismatch(entry.dependencyID)
        }
        return try DesignDependencyResolutionEvidence.RetentionRecord(
            sourceRevision: sourceRevision,
            dependencyID: entry.dependencyID,
            target: entry.target,
            contractIdentity: entry.retentionContractIdentity,
            outcome: .verified(
                authorityIdentity: receipt.authorityIdentity,
                evidenceReference: receipt.evidenceReference
            )
        )
    }

    private func verifyDatabaseInterface(
        _ entry: DesignDependencyLockEntry,
        sourceRevision: DesignRevisionReference,
        targetRevision: DesignRevisionReference
    ) async throws(XcircuiteWorkspaceEditScopeError)
        -> DesignDependencyResolutionEvidence.InterfaceRecord {
        guard let interfaceVerifier else {
            throw .dependencyInterfaceVerificationUnavailable(
                entry.dependencyID
            )
        }
        guard let mountID = mountIDByDatabaseID[targetRevision.databaseID],
              let handle = handles[mountID] else {
            throw .dependencyMountUnavailable(targetRevision.databaseID)
        }
        let snapshot: any DesignReadSnapshot
        do {
            snapshot = try await handle.openSnapshot(at: targetRevision)
        } catch let error {
            throw .dependencySnapshotOpenFailed(
                revision: targetRevision,
                error: error
            )
        }
        do {
            let receipt = try await interfaceVerifier.verify(
                XcircuiteDependencyInterfaceVerificationRequest(
                    sourceRevision: sourceRevision,
                    dependencyID: entry.dependencyID,
                    semanticRole: entry.semanticRole,
                    target: entry.target,
                    expectedInterfaceDigest: entry.interfaceDigest,
                    resolvedTarget: .databaseSnapshot(
                        DesignReadSnapshotView(snapshot)
                    )
                )
            )
            _ = await snapshot.close()
            return try interfaceRecord(
                entry: entry,
                sourceRevision: sourceRevision,
                receipt: receipt
            )
        } catch let error as XcircuiteWorkspaceEditScopeError {
            _ = await snapshot.close()
            throw error
        } catch {
            _ = await snapshot.close()
            throw .dependencyInterfaceVerificationFailed(
                dependencyID: entry.dependencyID,
                reason: String(describing: error)
            )
        }
    }

    private func verifyArtifactInterface(
        _ entry: DesignDependencyLockEntry,
        sourceRevision: DesignRevisionReference,
        artifactRecord: DesignDependencyResolutionEvidence.ArtifactRecord
    ) async throws(XcircuiteWorkspaceEditScopeError)
        -> DesignDependencyResolutionEvidence.InterfaceRecord {
        guard let interfaceVerifier else {
            throw .dependencyInterfaceVerificationUnavailable(
                entry.dependencyID
            )
        }
        let receipt: XcircuiteDependencyInterfaceVerificationReceipt
        do {
            receipt = try await interfaceVerifier.verify(
                XcircuiteDependencyInterfaceVerificationRequest(
                    sourceRevision: sourceRevision,
                    dependencyID: entry.dependencyID,
                    semanticRole: entry.semanticRole,
                    target: entry.target,
                    expectedInterfaceDigest: entry.interfaceDigest,
                    resolvedTarget: .artifact(
                        reference: artifactRecord.reference,
                        accessReceipt: artifactRecord.accessReceipt
                    )
                )
            )
        } catch {
            throw .dependencyInterfaceVerificationFailed(
                dependencyID: entry.dependencyID,
                reason: String(describing: error)
            )
        }
        return try interfaceRecord(
            entry: entry,
            sourceRevision: sourceRevision,
            receipt: receipt
        )
    }

    private func interfaceRecord(
        entry: DesignDependencyLockEntry,
        sourceRevision: DesignRevisionReference,
        receipt: XcircuiteDependencyInterfaceVerificationReceipt
    ) throws(XcircuiteWorkspaceEditScopeError)
        -> DesignDependencyResolutionEvidence.InterfaceRecord {
        guard receipt.target == entry.target,
              receipt.interfaceDigest == entry.interfaceDigest else {
            throw .dependencyInterfaceReceiptMismatch(entry.dependencyID)
        }
        return try DesignDependencyResolutionEvidence.InterfaceRecord(
            sourceRevision: sourceRevision,
            dependencyID: entry.dependencyID,
            target: entry.target,
            interfaceDigest: entry.interfaceDigest,
            verifierIdentity: receipt.verifierIdentity,
            evidenceReference: receipt.evidenceReference
        )
    }

    private static func databaseNodeID(
        _ revision: DesignRevisionReference
    ) -> String {
        "database:\(revision.databaseID.description):revision:\(revision.revisionID.description)"
    }

    private static func artifactNodeID(_ artifactID: ArtifactID) -> String {
        "artifact:\(artifactID.description)"
    }

    private static func retentionKey(
        sourceRevision: DesignRevisionReference,
        dependencyID: DesignDependencyID
    ) -> String {
        sourceRevision.databaseID.description
            + ":" + sourceRevision.revisionID.description
            + ":" + dependencyID.rawValue
    }

    private static func revisionOrder(
        _ lhs: DesignRevisionReference,
        _ rhs: DesignRevisionReference
    ) -> Bool {
        (lhs.databaseID.description, lhs.revisionID.description)
            < (rhs.databaseID.description, rhs.revisionID.description)
    }
}
