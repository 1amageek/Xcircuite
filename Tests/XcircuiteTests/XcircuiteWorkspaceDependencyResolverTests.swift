import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import Foundation
import Testing
@testable import Xcircuite

@Suite("Workspace dependency resolver")
struct XcircuiteWorkspaceDependencyResolverTests {
    @Test("Exact dependency cycles are rejected")
    func rejectsExactCycle() async throws {
        let fixture = try ResolverFixture()
        let firstLock = try fixture.lock(
            dependency: "first-to-second",
            target: fixture.secondRevision
        )
        let secondLock = try fixture.lock(
            dependency: "second-to-first",
            target: fixture.firstRevision
        )
        let resolver = try fixture.resolver(
            firstLock: firstLock,
            secondLock: secondLock
        )

        do {
            _ = try await resolver.resolve(
                rootRevision: fixture.firstRevision,
                rootMountID: fixture.firstMount.mountID
            )
            Issue.record("An exact dependency cycle was accepted.")
        } catch XcircuiteWorkspaceEditScopeError.dependencyCycle(let revision) {
            #expect(revision == fixture.firstRevision)
        } catch {
            Issue.record("Unexpected cycle error: \(error)")
        }
    }

    @Test("A tampered direct lock root is rejected before graph publication")
    func rejectsDependencyRootTamper() async throws {
        let fixture = try ResolverFixture()
        let firstLock = try fixture.lock(
            dependency: "first-to-second",
            target: fixture.secondRevision
        )
        let resolver = try fixture.resolver(
            firstLock: firstLock,
            secondLock: try DesignDependencyLock(entries: []),
            firstRootOverride: try fixture.digest("tampered-root")
        )

        do {
            _ = try await resolver.resolve(
                rootRevision: fixture.firstRevision,
                rootMountID: fixture.firstMount.mountID
            )
            Issue.record("A tampered dependency root was accepted.")
        } catch XcircuiteWorkspaceEditScopeError.dependencyLockDigestMismatch(
            let revision
        ) {
            #expect(revision == fixture.firstRevision)
        } catch {
            Issue.record("Unexpected dependency-root error: \(error)")
        }
    }

    @Test("Exact schema requirements are checked against the target snapshot")
    func rejectsSchemaMismatch() async throws {
        let fixture = try ResolverFixture()
        let incompatibleMember = DesignSchemaBundleMember(
            schemaID: fixture.schemaMember.schemaID,
            version: SchemaVersion(major: 2, minor: 0, patch: 0),
            canonicalDigest: try fixture.digest("incompatible-schema")
        )
        let firstLock = try fixture.lock(
            dependency: "first-to-second",
            target: fixture.secondRevision,
            requiredSchemas: [incompatibleMember]
        )
        let resolver = try fixture.resolver(
            firstLock: firstLock,
            secondLock: try DesignDependencyLock(entries: [])
        )

        do {
            _ = try await resolver.resolve(
                rootRevision: fixture.firstRevision,
                rootMountID: fixture.firstMount.mountID
            )
            Issue.record("An incompatible exact dependency schema was accepted.")
        } catch XcircuiteWorkspaceEditScopeError.requiredDependencySchemaMismatch(
            let dependencyID,
            let schemaID
        ) {
            #expect(dependencyID.rawValue == "first-to-second")
            #expect(schemaID == fixture.schemaMember.schemaID)
        } catch {
            Issue.record("Unexpected schema mismatch error: \(error)")
        }
    }

    @Test("Resolved semantic closure must match the stored graph digest")
    func rejectsSemanticGraphDigestMismatch() async throws {
        let fixture = try ResolverFixture()
        let resolver = try fixture.resolver(
            firstLock: fixture.lock(
                dependency: "first-to-second",
                target: fixture.secondRevision
            ),
            secondLock: DesignDependencyLock(entries: [])
        )

        do {
            _ = try await resolver.resolve(
                rootRevision: fixture.firstRevision,
                rootMountID: fixture.firstMount.mountID
            )
            Issue.record("A mismatched semantic graph digest was accepted.")
        } catch XcircuiteWorkspaceEditScopeError
            .semanticDependencyGraphDigestMismatch(let revision, _, _) {
            #expect(revision == fixture.firstRevision)
        } catch {
            Issue.record("Unexpected semantic graph error: \(error)")
        }
    }

    @Test("Required retention fails closed without an authority verifier")
    func rejectsMissingRetentionVerifier() async throws {
        let fixture = try ResolverFixture()
        let resolver = try fixture.resolver(
            firstLock: fixture.lock(
                dependency: "retained-library",
                target: fixture.secondRevision,
                retentionContractIdentity: "published-library-v1"
            ),
            secondLock: DesignDependencyLock(entries: [])
        )

        do {
            _ = try await resolver.resolve(
                rootRevision: fixture.firstRevision,
                rootMountID: fixture.firstMount.mountID
            )
            Issue.record("A required retention contract was accepted without a verifier.")
        } catch XcircuiteWorkspaceEditScopeError
            .dependencyRetentionVerificationUnavailable(
                let dependencyID,
                let contractIdentity
            ) {
            #expect(dependencyID.rawValue == "retained-library")
            #expect(contractIdentity == "published-library-v1")
        } catch {
            Issue.record("Unexpected retention error: \(error)")
        }
    }

    @Test("Interface receipt mismatch is rejected")
    func rejectsInterfaceReceiptMismatch() async throws {
        let fixture = try ResolverFixture()
        let resolver = try fixture.resolver(
            firstLock: fixture.lock(
                dependency: "first-to-second",
                target: fixture.secondRevision
            ),
            secondLock: DesignDependencyLock(entries: []),
            interfaceVerifier: ResolverTestMismatchedInterfaceVerifier()
        )

        do {
            _ = try await resolver.resolve(
                rootRevision: fixture.firstRevision,
                rootMountID: fixture.firstMount.mountID
            )
            Issue.record("A mismatched interface receipt was accepted.")
        } catch XcircuiteWorkspaceEditScopeError
            .dependencyInterfaceReceiptMismatch(let dependencyID) {
            #expect(dependencyID.rawValue == "first-to-second")
        } catch {
            Issue.record("Unexpected interface receipt error: \(error)")
        }
    }

    @Test("Required retention is preserved as verified resolution evidence")
    func recordsVerifiedRetention() async throws {
        let fixture = try ResolverFixture()
        let lock = try fixture.lock(
            dependency: "retained-library",
            target: fixture.secondRevision,
            retentionContractIdentity: "published-library-v1"
        )
        let resolver = try fixture.resolver(
            firstLock: lock,
            secondLock: DesignDependencyLock(entries: []),
            firstSemanticGraphDigestOverride: fixture.semanticGraphDigest(
                for: lock
            ),
            retentionVerifier: ResolverTestRetentionVerifier()
        )

        let resolution = try await resolver.resolve(
            rootRevision: fixture.firstRevision,
            rootMountID: fixture.firstMount.mountID
        )

        #expect(resolution.retentionRecords.count == 1)
        #expect(resolution.interfaceRecords.count == 1)
        guard case .verified(let authorityIdentity, let evidenceReference)
            = resolution.retentionRecords[0].outcome else {
            Issue.record("Required retention was not recorded as verified.")
            return
        }
        #expect(authorityIdentity == "resolver-test-retention-authority")
        #expect(evidenceReference.descriptor.kind == .evidence)
    }
}

private struct ResolverFixture {
    let firstRevision: DesignRevisionReference
    let secondRevision: DesignRevisionReference
    let firstMount: XcircuiteDesignDatabaseMount
    let secondMount: XcircuiteDesignDatabaseMount
    let schemaMember: DesignSchemaBundleMember
    let schemaBundle: DesignSchemaBundle
    let capabilities: DesignCapabilitySet
    let grants: DesignDatabaseAuthorizationGrantSet

    init() throws {
        firstRevision = DesignRevisionReference(
            databaseID: try DesignDatabaseID(high: 201, low: 1),
            revisionID: DesignRevisionID(high: 201, low: 2)
        )
        secondRevision = DesignRevisionReference(
            databaseID: try DesignDatabaseID(high: 202, low: 1),
            revisionID: DesignRevisionID(high: 202, low: 2)
        )
        let schemaDigest = try Self.makeDigest("resolver-schema")
        schemaMember = DesignSchemaBundleMember(
            schemaID: try DesignSchemaID(rawValue: "lsi.resolver.fixture"),
            version: .v1,
            canonicalDigest: schemaDigest
        )
        schemaBundle = try DesignSchemaBundle(
            members: [schemaMember],
            rootDigest: schemaDigest
        )
        capabilities = try DesignCapabilitySet([])
        grants = DesignDatabaseAuthorizationGrantSet([.read])
        let profileID = try XcircuiteDatabaseProviderProfileID(
            rawValue: "resolver-profile"
        )
        firstMount = try Self.makeMount(
            id: "first",
            databaseID: firstRevision.databaseID,
            profileID: profileID
        )
        secondMount = try Self.makeMount(
            id: "second",
            databaseID: secondRevision.databaseID,
            profileID: profileID
        )
    }

    func lock(
        dependency: String,
        target: DesignRevisionReference,
        requiredSchemas: [DesignSchemaBundleMember] = [],
        retentionContractIdentity: String = "not-required"
    ) throws -> DesignDependencyLock {
        try DesignDependencyLock(entries: [
            DesignDependencyLockEntry(
                dependencyID: DesignDependencyID(rawValue: dependency),
                semanticRole: "fixture-dependency",
                target: .databaseRevision(target),
                requiredSchemas: requiredSchemas,
                interfaceDigest: try digest("\(dependency)-interface"),
                retentionContractIdentity: retentionContractIdentity
            ),
        ])
    }

    func resolver(
        firstLock: DesignDependencyLock,
        secondLock: DesignDependencyLock,
        firstRootOverride: ContentDigest? = nil,
        firstSemanticGraphDigestOverride: ContentDigest? = nil,
        retentionVerifier: (
            any XcircuiteDependencyRetentionVerifying
        )? = nil,
        interfaceVerifier: (
            any XcircuiteDependencyInterfaceVerifying
        )? = ResolverTestInterfaceVerifier()
    ) throws -> XcircuiteWorkspaceDependencyResolver {
        let firstDescriptor = try descriptor(
            revision: firstRevision,
            lock: firstLock,
            rootOverride: firstRootOverride,
            semanticGraphDigestOverride: firstSemanticGraphDigestOverride
        )
        let secondDescriptor = try descriptor(
            revision: secondRevision,
            lock: secondLock
        )
        return XcircuiteWorkspaceDependencyResolver(
            mountsByID: [
                firstMount.mountID: firstMount,
                secondMount.mountID: secondMount,
            ],
            handles: [
                firstMount.mountID: try ResolverTestHandle(
                    descriptor: firstDescriptor,
                    schemaBundle: schemaBundle,
                    capabilities: capabilities,
                    grants: grants
                ),
                secondMount.mountID: try ResolverTestHandle(
                    descriptor: secondDescriptor,
                    schemaBundle: schemaBundle,
                    capabilities: capabilities,
                    grants: grants
                ),
            ],
            retentionVerifier: retentionVerifier,
            interfaceVerifier: interfaceVerifier,
            budget: try XcircuiteDependencyResolutionBudget()
        )
    }

    func semanticGraphDigest(
        for lock: DesignDependencyLock
    ) throws -> ContentDigest {
        var nodes: [DesignSemanticDependencyGraphIdentity.Node] = []
        for entry in lock.entries {
            switch entry.target {
            case .databaseRevision(let revision):
                nodes.append(
                    try DesignSemanticDependencyGraphIdentity.Node(
                        target: entry.target,
                        stateDigest: digest(
                            "state-\(revision.revisionID.description)"
                        ),
                        designSchemaBundleDigest: schemaBundle.rootDigest
                    )
                )
            case .artifactContent:
                nodes.append(
                    try DesignSemanticDependencyGraphIdentity.Node(
                        target: entry.target
                    )
                )
            }
        }
        let identity = try DesignSemanticDependencyGraphIdentity(
            nodes: nodes,
            edges: lock.entries.map {
                DesignSemanticDependencyGraphIdentity.Edge(
                    source: .root,
                    dependency: $0
                )
            }
        )
        return try DesignSemanticDependencyGraphDigest.root(
            identity,
            using: SHA256ContentDigester()
        )
    }

    func digest(_ value: String) throws -> ContentDigest {
        try Self.makeDigest(value)
    }

    private func descriptor(
        revision: DesignRevisionReference,
        lock: DesignDependencyLock,
        rootOverride: ContentDigest? = nil,
        semanticGraphDigestOverride: ContentDigest? = nil
    ) throws -> ResolverSnapshotDescriptor {
        let semanticGraphDigest: ContentDigest
        if let semanticGraphDigestOverride {
            semanticGraphDigest = semanticGraphDigestOverride
        } else if lock.entries.isEmpty {
            semanticGraphDigest = try DesignSemanticDependencyGraphDigest.root(
                DesignSemanticDependencyGraphIdentity(nodes: [], edges: []),
                using: SHA256ContentDigester()
            )
        } else {
            semanticGraphDigest = try digest(
                "graph-\(revision.revisionID.description)"
            )
        }
        return ResolverSnapshotDescriptor(
            revision: revision,
            stateDigest: try digest("state-\(revision.revisionID.description)"),
            dependencyLock: lock,
            dependencyRootDigest: try rootOverride
                ?? DesignDependencyLockDigest.root(
                    lock,
                    using: SHA256ContentDigester()
                ),
            semanticGraphDigest: semanticGraphDigest
        )
    }

    private static func makeDigest(_ value: String) throws -> ContentDigest {
        try SHA256ContentDigester().digest(data: Data(value.utf8))
    }

    private static func makeMount(
        id: String,
        databaseID: DesignDatabaseID,
        profileID: XcircuiteDatabaseProviderProfileID
    ) throws -> XcircuiteDesignDatabaseMount {
        try XcircuiteDesignDatabaseMount(
            mountID: XcircuiteDatabaseMountID(rawValue: id),
            alias: XcircuiteDatabaseMountAlias(rawValue: "\(id)-alias"),
            providerProfileID: profileID,
            availabilityReference: XcircuiteDesignDatabaseAvailabilityReference(
                namespace: "resolver",
                segments: [id]
            ),
            expectedDatabaseID: databaseID,
            requestedAuthorization: DesignDatabaseAuthorizationGrantSet([.read]),
            requiredFeatureCapabilities: [],
            necessity: .required,
            cachePolicy: .providerOnly
        )
    }
}

private struct ResolverTestInterfaceVerifier:
    XcircuiteDependencyInterfaceVerifying
{
    func verify(
        _ request: XcircuiteDependencyInterfaceVerificationRequest
    ) async throws -> XcircuiteDependencyInterfaceVerificationReceipt {
        XcircuiteDependencyInterfaceVerificationReceipt(
            target: request.target,
            interfaceDigest: request.expectedInterfaceDigest,
            verifierIdentity: "resolver-test-interface-verifier",
            evidenceReference: ArtifactReference(
                id: try ArtifactID(
                    digest: request.expectedInterfaceDigest,
                    byteCount: 0
                ),
                descriptor: ArtifactDescriptor(
                    role: .output,
                    kind: .evidence,
                    format: .json
                )
            )
        )
    }
}

private struct ResolverTestMismatchedInterfaceVerifier:
    XcircuiteDependencyInterfaceVerifying
{
    func verify(
        _ request: XcircuiteDependencyInterfaceVerificationRequest
    ) async throws -> XcircuiteDependencyInterfaceVerificationReceipt {
        let mismatchedDigest = try SHA256ContentDigester().digest(
            data: Data("mismatched-interface".utf8)
        )
        return XcircuiteDependencyInterfaceVerificationReceipt(
            target: request.target,
            interfaceDigest: mismatchedDigest,
            verifierIdentity: "resolver-test-mismatched-interface-verifier",
            evidenceReference: ArtifactReference(
                id: try ArtifactID(
                    digest: mismatchedDigest,
                    byteCount: 0
                ),
                descriptor: ArtifactDescriptor(
                    role: .output,
                    kind: .evidence,
                    format: .json
                )
            )
        )
    }
}

private struct ResolverTestRetentionVerifier:
    XcircuiteDependencyRetentionVerifying
{
    func verify(
        _ request: XcircuiteDependencyRetentionVerificationRequest
    ) async throws -> XcircuiteDependencyRetentionVerificationReceipt {
        let evidenceDigest = try SHA256ContentDigester().digest(
            data: Data(request.contractIdentity.utf8)
        )
        return XcircuiteDependencyRetentionVerificationReceipt(
            target: request.target,
            contractIdentity: request.contractIdentity,
            authorityIdentity: "resolver-test-retention-authority",
            evidenceReference: ArtifactReference(
                id: try ArtifactID(
                    digest: evidenceDigest,
                    byteCount: 0
                ),
                descriptor: ArtifactDescriptor(
                    role: .output,
                    kind: .evidence,
                    format: .json
                )
            )
        )
    }
}

private struct ResolverSnapshotDescriptor: Sendable {
    let revision: DesignRevisionReference
    let stateDigest: ContentDigest
    let dependencyLock: DesignDependencyLock
    let dependencyRootDigest: ContentDigest
    let semanticGraphDigest: ContentDigest
}

private actor ResolverTestHandle: DesignDatabaseHandle {
    nonisolated let databaseID: DesignDatabaseID
    nonisolated let authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID
    nonisolated let featureCapabilities: DesignCapabilitySet
    nonisolated let authorizationGrants: DesignDatabaseAuthorizationGrantSet
    nonisolated let genesisRevision: DesignRevisionReference

    private let descriptor: ResolverSnapshotDescriptor
    private let schemaBundle: DesignSchemaBundle

    init(
        descriptor: ResolverSnapshotDescriptor,
        schemaBundle: DesignSchemaBundle,
        capabilities: DesignCapabilitySet,
        grants: DesignDatabaseAuthorizationGrantSet
    ) throws {
        self.descriptor = descriptor
        self.schemaBundle = schemaBundle
        databaseID = descriptor.revision.databaseID
        genesisRevision = descriptor.revision
        authorizationSubjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: descriptor.revision.databaseID.high,
            low: descriptor.revision.databaseID.low
        )
        featureCapabilities = capabilities
        authorizationGrants = grants
    }

    func resolve(
        _ selector: DesignRevisionSelector
    ) async throws(DesignDatabaseError) -> DesignRevisionReference {
        descriptor.revision
    }

    func openSnapshot(
        at revision: DesignRevisionReference
    ) async throws(DesignDatabaseError) -> any DesignReadSnapshot {
        guard revision == descriptor.revision else {
            throw .revisionNotFound(revision)
        }
        return try ResolverTestSnapshot(
            descriptor: descriptor,
            schemaBundle: schemaBundle
        )
    }

    func diff(
        _ request: DesignRevisionDiffRequest
    ) async throws(DesignDatabaseError) -> DesignRevisionDiff {
        throw .closed
    }

    func assessDisjointMerge(
        _ request: DesignDisjointMergeRequest
    ) async throws(DesignDatabaseError) -> DesignDisjointMergeAssessment {
        throw .closed
    }

    func submit(
        _ submission: DesignCommitSubmission
    ) async throws(DesignDatabaseError) -> DesignCommitResult {
        throw .closed
    }

    func commitStatus(
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) async throws(DesignDatabaseError) -> DesignCommitStatus {
        throw .closed
    }

    func compareAndSetReference(
        _ request: DesignReferenceUpdateRequest
    ) async throws(DesignDatabaseError) -> DesignReferenceUpdateResult {
        throw .closed
    }

    func referenceStatus(
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) async throws(DesignDatabaseError) -> DesignReferenceUpdateStatus {
        throw .closed
    }

    func retain(
        _ request: DesignRevisionRetentionRequest
    ) async throws(DesignDatabaseError) -> DesignRevisionRetentionSubmission {
        throw .closed
    }

    func releaseRetention(
        _ request: DesignRevisionRetentionReleaseRequest
    ) async throws(DesignDatabaseError) -> DesignRevisionRetentionSubmission {
        throw .closed
    }

    func currentRetentionClaim(
        claimID: DesignRevisionRetentionID
    ) async throws(DesignDatabaseError) -> DesignRevisionRetentionClaim? {
        throw .closed
    }

    func retentionStatus(
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) async throws(DesignDatabaseError) -> DesignRevisionRetentionStatus {
        throw .closed
    }

    func close() async -> DesignDatabaseTermination {
        .closed
    }
}

private actor ResolverTestSnapshot: DesignReadSnapshot {
    nonisolated let revision: DesignRevisionReference
    nonisolated let parents: [DesignRevisionReference] = []
    nonisolated let stateDigest: ContentDigest
    nonisolated let designSchemaBundle: DesignSchemaBundle
    nonisolated let designSchemaBundleDigest: ContentDigest
    nonisolated let directDependencyLock: DesignDependencyLock
    nonisolated let dependencyRootDigest: ContentDigest
    nonisolated let semanticDependencyGraphDigest: ContentDigest
    nonisolated let facetRoots: [DesignFacetRoot] = []
    nonisolated let directChangeRootDigest: ContentDigest
    nonisolated let projectionSemantics: [DesignProjectionSemanticDescriptor] = []
    nonisolated let materializationBindings: DesignProjectionMaterializationBindingSet

    private var isClosed = false

    init(
        descriptor: ResolverSnapshotDescriptor,
        schemaBundle: DesignSchemaBundle
    ) throws(DesignDatabaseError) {
        revision = descriptor.revision
        stateDigest = descriptor.stateDigest
        designSchemaBundle = schemaBundle
        designSchemaBundleDigest = schemaBundle.rootDigest
        directDependencyLock = descriptor.dependencyLock
        dependencyRootDigest = descriptor.dependencyRootDigest
        semanticDependencyGraphDigest = descriptor.semanticGraphDigest
        directChangeRootDigest = descriptor.stateDigest
        materializationBindings = try DesignProjectionMaterializationBindingSet([])
    }

    func query(
        _ request: DesignQueryRequest
    ) async throws(DesignDatabaseError) -> DesignQueryPage {
        guard !isClosed else { throw .closed }
        throw .projectionUnavailable(request.family)
    }

    func close() async -> DesignSnapshotTermination {
        guard !isClosed else { return .alreadyClosed }
        isClosed = true
        return .closed
    }
}
