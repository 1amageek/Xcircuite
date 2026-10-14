import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignDatabaseRuntime
import DesignFlowKernel
import Foundation
import LogicIR
import LogicDesignSerialization
import RTLVerificationCore
import Testing
@testable import Xcircuite
import XcircuiteFlowCLISupport

@Suite("Database-bound candidate CLI")
struct XcircuiteFlowCLIDatabaseCandidateExecutionTests {
    @Test("database creation persists the exact secret-free mount")
    func createsDatabaseAndPersistsMountThroughInjectedCreator() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "database-create-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 620, low: 1)
        let genesisRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 620, low: 2)
        )
        let mount = try makeMount(
            mountID: mountID,
            databaseID: databaseID,
            requestedAuthorization: [.read]
        )
        let requestDigest = try digest("a")
        let request = try XcircuiteDatabaseCreationRequest(
            mount: mount,
            genesisRevisionID: genesisRevision.revisionID,
            operationID: DesignDatabaseOperationID(
                rawValue: "create-design"
            ),
            declaredFeatureCapabilities: DesignCapabilitySet([]),
            expectedRequestDigest: requestDigest
        )
        let requestPath = root.appending(path: "database-create.json")
        try JSONEncoder().encode(request).write(
            to: requestPath,
            options: .atomic
        )
        let creator = DatabaseCLICreator(
            expectedRoot: root,
            execution: .created(XcircuiteCreatedDatabase(
                mountID: mountID,
                databaseID: databaseID,
                genesisRevision: genesisRevision,
                exactMainRevision: genesisRevision,
                designSchemaBundleDigest: try digest("b"),
                registrationDigest: try digest("c"),
                requestDigest: requestDigest,
                featureCapabilities: try DesignCapabilitySet([]),
                effectiveAuthorization:
                    DesignDatabaseAuthorizationGrantSet([.read])
            ))
        )

        let outputText = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "create-database",
                "--project-root",
                root.path(percentEncoded: false),
                "--request",
                requestPath.path(percentEncoded: false),
            ],
            context: XcircuiteFlowCLIExecutionContext(
                databaseCreator: creator
            )
        )
        let output = try JSONDecoder().decode(
            XcircuiteFlowCLIDatabaseCreationOutput.self,
            from: try #require(outputText.data(using: .utf8))
        )

        #expect(output.mountPersistence == .persisted)
        guard case .created(let created) = output.execution else {
            Issue.record("The CLI did not return the created database result.")
            return
        }
        #expect(created.exactMainRevision == genesisRevision)
        #expect(created.requestDigest == requestDigest)
        #expect(try await store.loadManifest().databaseMounts == [mount])
        #expect(await creator.requestCount() == 1)
    }

    @Test("database creation rejects authorization outside the mount contract")
    func rejectsCreatedDatabaseAuthorizationMismatch() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "database-create-authorization-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 623, low: 1)
        let genesisRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 623, low: 2)
        )
        let mount = try makeMount(
            mountID: mountID,
            databaseID: databaseID,
            requestedAuthorization: [.read]
        )
        let requestDigest = try digest("2")
        let request = try XcircuiteDatabaseCreationRequest(
            mount: mount,
            genesisRevisionID: genesisRevision.revisionID,
            operationID: DesignDatabaseOperationID(
                rawValue: "create-design-authorization-mismatch"
            ),
            declaredFeatureCapabilities: DesignCapabilitySet([]),
            expectedRequestDigest: requestDigest
        )
        let requestPath = root.appending(
            path: "database-create-authorization.json"
        )
        try JSONEncoder().encode(request).write(
            to: requestPath,
            options: .atomic
        )
        let creator = DatabaseCLICreator(
            expectedRoot: root,
            execution: .created(XcircuiteCreatedDatabase(
                mountID: mountID,
                databaseID: databaseID,
                genesisRevision: genesisRevision,
                exactMainRevision: genesisRevision,
                designSchemaBundleDigest: try digest("3"),
                registrationDigest: try digest("4"),
                requestDigest: requestDigest,
                featureCapabilities: try DesignCapabilitySet([]),
                effectiveAuthorization:
                    DesignDatabaseAuthorizationGrantSet([.read, .administer])
            ))
        )

        await #expect(throws: XcircuiteFlowCLIError.self) {
            _ = try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "create-database",
                    "--project-root",
                    root.path(percentEncoded: false),
                    "--request",
                    requestPath.path(percentEncoded: false),
                ],
                context: XcircuiteFlowCLIExecutionContext(
                    databaseCreator: creator
                )
            )
        }
        #expect(try await store.loadManifest().databaseMounts.isEmpty)
        #expect(await creator.requestCount() == 1)
    }

    @Test("unknown database creation outcome leaves the manifest unchanged")
    func preservesManifestWhenDatabaseCreationOutcomeIsUnknown() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "database-create-unknown-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 621, low: 1)
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: 621,
            low: 2
        )
        let mount = try makeMount(
            mountID: mountID,
            databaseID: databaseID,
            requestedAuthorization: [.read]
        )
        let requestDigest = try digest("d")
        let operationID = try DesignDatabaseOperationID(
            rawValue: "create-design-unknown"
        )
        let request = try XcircuiteDatabaseCreationRequest(
            mount: mount,
            genesisRevisionID: DesignRevisionID(high: 621, low: 3),
            operationID: operationID,
            declaredFeatureCapabilities: DesignCapabilitySet([]),
            expectedRequestDigest: requestDigest
        )
        let requestPath = root.appending(
            path: "database-create-unknown.json"
        )
        try JSONEncoder().encode(request).write(
            to: requestPath,
            options: .atomic
        )
        let unknown = XcircuiteDatabaseCreationUnknown(
            operation: DesignDatabaseOperationReference(
                databaseID: databaseID,
                authorizationSubjectScopeID: subjectScopeID,
                operationID: operationID
            ),
            requestDigest: requestDigest
        )
        let creator = DatabaseCLICreator(
            expectedRoot: root,
            execution: .outcomeUnknown(unknown)
        )

        let outputText = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "create-database",
                "--project-root",
                root.path(percentEncoded: false),
                "--request",
                requestPath.path(percentEncoded: false),
            ],
            context: XcircuiteFlowCLIExecutionContext(
                databaseCreator: creator
            )
        )
        let output = try JSONDecoder().decode(
            XcircuiteFlowCLIDatabaseCreationOutput.self,
            from: try #require(outputText.data(using: .utf8))
        )

        #expect(output.mountPersistence == .notAttemptedOutcomeUnknown)
        guard case .outcomeUnknown(let returnedUnknown) = output.execution else {
            Issue.record("The CLI did not preserve the unknown outcome.")
            return
        }
        #expect(returnedUnknown == unknown)
        #expect(try await store.loadManifest().databaseMounts.isEmpty)
    }

    @Test("database open returns the exact mounted main snapshot")
    func opensExactMountedMainThroughInjectedHost() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "database-open-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 622, low: 1)
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: 622,
            low: 2
        )
        let revision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 622, low: 3)
        )
        let mount = try makeMount(
            mountID: mountID,
            databaseID: databaseID,
            requestedAuthorization: [.read]
        )
        _ = try await store.upsertDatabaseMount(mount)
        let request = XcircuiteFlowCLIDatabaseOpenRequest(
            targetMountID: mountID
        )
        let requestPath = root.appending(path: "database-open.json")
        try JSONEncoder().encode(request).write(
            to: requestPath,
            options: .atomic
        )
        let schemaDigest = try digest("e")
        let dependencyDigest = try digest("f")
        let graphDigest = try digest("1")
        let handle = try DatabaseCandidateCLIHandle(
            databaseID: databaseID,
            subjectScopeID: subjectScopeID,
            baseRevision: revision,
            candidateRevision: revision,
            schemaDigest: schemaDigest,
            dependencyDigest: dependencyDigest,
            graphDigest: graphDigest,
            grants: [.read]
        )
        let session = XcircuiteWorkspaceSession(
            mountResolutions: [
                .mounted(XcircuiteResolvedDatabaseMount(
                    mountID: mountID,
                    alias: mount.alias,
                    databaseID: databaseID,
                    exactMainRevision: revision
                )),
            ],
            mounts: [mount],
            providerOrder: [],
            providers: [:],
            handles: [mountID: handle],
            artifactBindings: [],
            artifactAccessor: nil,
            retentionVerifier: nil,
            interfaceVerifier: nil
        )
        let host = DatabaseCandidateCLIHost(
            expectedRoot: root,
            expectedMountID: mountID,
            session: session
        )

        let outputText = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "open-database-mount",
                "--project-root",
                root.path(percentEncoded: false),
                "--request",
                requestPath.path(percentEncoded: false),
            ],
            context: XcircuiteFlowCLIExecutionContext(databaseHost: host)
        )
        let output = try JSONDecoder().decode(
            XcircuiteFlowCLIDatabaseOpenOutput.self,
            from: try #require(outputText.data(using: .utf8))
        )

        #expect(output.targetMountID == mountID)
        #expect(output.databaseID == databaseID)
        #expect(output.exactMainRevision == revision)
        #expect(output.snapshot.revision == revision)
        #expect(output.snapshot.designSchemaBundleDigest == schemaDigest)
        #expect(output.snapshot.dependencyRootDigest == dependencyDigest)
        #expect(output.snapshot.semanticDependencyGraphDigest == graphDigest)
        #expect(await session.shutdown() == .alreadyClosed)
    }

    @Test("database open rejects authorization outside the manifest contract")
    func rejectsOpenedDatabaseAuthorizationMismatch() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "database-open-authorization-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 624, low: 1)
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: 624,
            low: 2
        )
        let revision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 624, low: 3)
        )
        let mount = try makeMount(
            mountID: mountID,
            databaseID: databaseID,
            requestedAuthorization: [.read]
        )
        _ = try await store.upsertDatabaseMount(mount)
        let requestPath = root.appending(
            path: "database-open-authorization.json"
        )
        try JSONEncoder().encode(
            XcircuiteFlowCLIDatabaseOpenRequest(targetMountID: mountID)
        ).write(to: requestPath, options: .atomic)
        let handle = try DatabaseCandidateCLIHandle(
            databaseID: databaseID,
            subjectScopeID: subjectScopeID,
            baseRevision: revision,
            candidateRevision: revision,
            schemaDigest: try digest("5"),
            dependencyDigest: try digest("6"),
            graphDigest: try digest("7"),
            grants: [.read, .administer]
        )
        let session = XcircuiteWorkspaceSession(
            mountResolutions: [
                .mounted(XcircuiteResolvedDatabaseMount(
                    mountID: mountID,
                    alias: mount.alias,
                    databaseID: databaseID,
                    exactMainRevision: revision
                )),
            ],
            mounts: [mount],
            providerOrder: [],
            providers: [:],
            handles: [mountID: handle],
            artifactBindings: [],
            artifactAccessor: nil,
            retentionVerifier: nil,
            interfaceVerifier: nil
        )
        let host = DatabaseCandidateCLIHost(
            expectedRoot: root,
            expectedMountID: mountID,
            session: session
        )

        await #expect(throws: XcircuiteFlowCLIError.self) {
            _ = try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "open-database-mount",
                    "--project-root",
                    root.path(percentEncoded: false),
                    "--request",
                    requestPath.path(percentEncoded: false),
                ],
                context: XcircuiteFlowCLIExecutionContext(
                    databaseHost: host
                )
            )
        }
        #expect(await session.shutdown() == .alreadyClosed)
    }

    @Test("exact snapshot query returns one bounded typed page")
    func queriesExactSnapshotThroughInjectedHost() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "database-query-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 604, low: 1)
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: 604,
            low: 2
        )
        let revision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 604, low: 3)
        )
        let candidateRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 604, low: 4)
        )
        let mount = try makeMount(
            mountID: mountID,
            databaseID: databaseID
        )
        _ = try await store.upsertDatabaseMount(mount)
        let query = try DesignQueryRequest(
            family: .entity,
            maximumPageResultCount: 8,
            budget: DesignQueryBudget(
                maximumResultCount: 8,
                maximumNodeFetchCount: 16,
                maximumEncodedReadByteCount: 4_096,
                maximumDecodedByteCount: 4_096,
                maximumOutputByteCount: 4_096,
                maximumWorkCount: 64
            )
        )
        let request = XcircuiteFlowCLIDatabaseQueryRequest(
            targetMountID: mountID,
            revision: revision,
            query: query
        )
        let requestPath = root.appending(path: "database-query.json")
        try JSONEncoder().encode(request).write(
            to: requestPath,
            options: .atomic
        )
        let handle = try DatabaseCandidateCLIHandle(
            databaseID: databaseID,
            subjectScopeID: subjectScopeID,
            baseRevision: revision,
            candidateRevision: candidateRevision,
            schemaDigest: try digest("5"),
            dependencyDigest: try digest("6"),
            graphDigest: try digest("7"),
            queryBehavior: .emptyPage
        )
        let session = XcircuiteWorkspaceSession(
            mountResolutions: [
                .mounted(XcircuiteResolvedDatabaseMount(
                    mountID: mountID,
                    alias: mount.alias,
                    databaseID: databaseID,
                    exactMainRevision: revision
                )),
            ],
            mounts: [mount],
            providerOrder: [],
            providers: [:],
            handles: [mountID: handle],
            artifactBindings: [],
            artifactAccessor: nil,
            retentionVerifier: nil,
            interfaceVerifier: nil
        )
        let host = DatabaseCandidateCLIHost(
            expectedRoot: root,
            expectedMountID: mountID,
            session: session
        )

        let outputText = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "query-database-snapshot",
                "--project-root",
                root.path(percentEncoded: false),
                "--request",
                requestPath.path(percentEncoded: false),
            ],
            context: XcircuiteFlowCLIExecutionContext(databaseHost: host)
        )
        let outputData = try #require(outputText.data(using: .utf8))
        let output = try JSONDecoder().decode(
            XcircuiteFlowCLIDatabaseQueryOutput.self,
            from: outputData
        )

        #expect(output.schemaVersion == 1)
        #expect(output.targetMountID == mountID)
        #expect(output.revision == revision)
        #expect(output.page.revision == revision)
        #expect(output.page.rows.isEmpty)
        #expect(output.page.completion == .sourceExhausted)
        #expect(output.page.report.resultCount == 0)
        #expect(await handle.submissionCount() == 0)
        #expect(await session.shutdown() == .alreadyClosed)
    }

    @Test("exact dependency resolution returns separated graph evidence and edit scope")
    func resolvesExactDatabaseEditContextThroughInjectedHost() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "database-edit-context-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 608, low: 1)
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: 608,
            low: 2
        )
        let revision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 608, low: 3)
        )
        let mount = try makeMount(
            mountID: mountID,
            databaseID: databaseID
        )
        _ = try await store.upsertDatabaseMount(mount)
        let dependencyDigest = try DesignDependencyLockDigest.root(
            DesignDependencyLock(entries: []),
            using: SHA256ContentDigester()
        )
        let graphDigest = try DesignSemanticDependencyGraphDigest.root(
            DesignSemanticDependencyGraphIdentity(nodes: [], edges: []),
            using: SHA256ContentDigester()
        )
        let resolvedAt = try ExecutionTimestamp(
            secondsSinceUnixEpoch: 1_700_000_608
        )
        let operationID = try DesignDatabaseOperationID(
            rawValue: "resolve-edit-context"
        )
        let editBudget = try XcircuiteDesignEditBudget(
            maximumPayloadByteCount: 4_096,
            maximumPrimitiveMutationCount: 8,
            maximumValidationWorkUnitCount: 64
        )
        let resolutionBudget = try XcircuiteDependencyResolutionBudget(
            maximumMountCount: 2,
            maximumNodeCount: 4,
            maximumEdgeCount: 4,
            maximumArtifactPageByteCount: 4_096,
            maximumArtifactTotalByteCount: 8_192,
            maximumArtifactPageCount: 4,
            maximumArtifactWorkUnitCount: 8,
            maximumArtifactDurationNanoseconds: 1_000_000_000
        )
        let request = XcircuiteFlowCLIDatabaseEditContextRequest(
            targetMountID: mountID,
            baseRevision: revision,
            operationID: operationID,
            editBudget: editBudget,
            resolutionBudget: resolutionBudget,
            resolvedAt: resolvedAt
        )
        let requestPath = root.appending(path: "database-edit-context.json")
        try JSONEncoder().encode(request).write(
            to: requestPath,
            options: .atomic
        )
        let handle = try DatabaseCandidateCLIHandle(
            databaseID: databaseID,
            subjectScopeID: subjectScopeID,
            baseRevision: revision,
            candidateRevision: revision,
            schemaDigest: try digest("e"),
            dependencyDigest: dependencyDigest,
            graphDigest: graphDigest
        )
        let session = XcircuiteWorkspaceSession(
            mountResolutions: [
                .mounted(XcircuiteResolvedDatabaseMount(
                    mountID: mountID,
                    alias: mount.alias,
                    databaseID: databaseID,
                    exactMainRevision: revision
                )),
            ],
            mounts: [mount],
            providerOrder: [],
            providers: [:],
            handles: [mountID: handle],
            artifactBindings: [],
            artifactAccessor: nil,
            retentionVerifier: nil,
            interfaceVerifier: nil
        )
        let host = DatabaseCandidateCLIHost(
            expectedRoot: root,
            expectedMountID: mountID,
            session: session
        )

        let outputText = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "resolve-database-edit-context",
                "--project-root",
                root.path(percentEncoded: false),
                "--request",
                requestPath.path(percentEncoded: false),
            ],
            context: XcircuiteFlowCLIExecutionContext(databaseHost: host)
        )
        let outputData = try #require(outputText.data(using: .utf8))
        let output = try JSONDecoder().decode(
            XcircuiteFlowCLIDatabaseEditContextOutput.self,
            from: outputData
        )

        #expect(output.schemaVersion == 1)
        #expect(output.dependencyGraph.rootRevision == revision)
        #expect(output.dependencyGraph.nodes.count == 1)
        #expect(output.dependencyGraph.edges.isEmpty)
        #expect(output.resolutionEvidence.targetMountID == mountID)
        #expect(output.resolutionEvidence.budget == resolutionBudget)
        #expect(output.editScope.operationID == operationID)
        #expect(output.editScope.budget == editBudget)
        #expect(output.editScope.semanticGraphDigest == graphDigest)
        let graphData = try output.dependencyGraph.canonicalData()
        let graphText = try #require(String(data: graphData, encoding: .utf8))
        #expect(!graphText.contains(mount.providerProfileID.rawValue))
        #expect(!graphText.contains("workspace/tests/active-design"))
        #expect(await handle.submissionCount() == 0)
        #expect(await session.shutdown() == .alreadyClosed)
    }

    @Test("arbitrary exact revision diff returns one bounded typed result")
    func diffsExactRevisionsThroughInjectedHost() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "database-diff-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 605, low: 1)
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: 605,
            low: 2
        )
        let baseRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 605, low: 3)
        )
        let candidateRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 605, low: 4)
        )
        let mount = try makeMount(
            mountID: mountID,
            databaseID: databaseID
        )
        _ = try await store.upsertDatabaseMount(mount)
        let request = XcircuiteFlowCLIDatabaseDiffRequest(
            targetMountID: mountID,
            diff: try DesignRevisionDiffRequest(
                fromRevision: baseRevision,
                toRevision: candidateRevision,
                budget: DesignRevisionDiffBudget(
                    maximumFacetComparisonCount: 8
                )
            )
        )
        let requestPath = root.appending(path: "database-diff.json")
        try JSONEncoder().encode(request).write(
            to: requestPath,
            options: .atomic
        )
        let handle = try DatabaseCandidateCLIHandle(
            databaseID: databaseID,
            subjectScopeID: subjectScopeID,
            baseRevision: baseRevision,
            candidateRevision: candidateRevision,
            schemaDigest: try digest("8"),
            dependencyDigest: try digest("9"),
            graphDigest: try digest("a")
        )
        let session = XcircuiteWorkspaceSession(
            mountResolutions: [
                .mounted(XcircuiteResolvedDatabaseMount(
                    mountID: mountID,
                    alias: mount.alias,
                    databaseID: databaseID,
                    exactMainRevision: baseRevision
                )),
            ],
            mounts: [mount],
            providerOrder: [],
            providers: [:],
            handles: [mountID: handle],
            artifactBindings: [],
            artifactAccessor: nil,
            retentionVerifier: nil,
            interfaceVerifier: nil
        )
        let host = DatabaseCandidateCLIHost(
            expectedRoot: root,
            expectedMountID: mountID,
            session: session
        )

        let outputText = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "diff-database-revisions",
                "--project-root",
                root.path(percentEncoded: false),
                "--request",
                requestPath.path(percentEncoded: false),
            ],
            context: XcircuiteFlowCLIExecutionContext(databaseHost: host)
        )
        let outputData = try #require(outputText.data(using: .utf8))
        let output = try JSONDecoder().decode(
            XcircuiteFlowCLIDatabaseDiffOutput.self,
            from: outputData
        )

        #expect(output.schemaVersion == 1)
        #expect(output.targetMountID == mountID)
        #expect(output.diff.fromRevision == baseRevision)
        #expect(output.diff.toRevision == candidateRevision)
        #expect(output.diff.dependencyRootChanged)
        #expect(output.diff.resourceReport.maximumFacetComparisonCount == 8)
        #expect(await handle.diffCount() == 1)
        #expect(await handle.submissionCount() == 0)
        #expect(await session.shutdown() == .alreadyClosed)
    }

    @Test("disjoint merge assessment returns one bounded typed result")
    func assessesDisjointMergeThroughInjectedHost() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "database-merge-assessment-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 607, low: 1)
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: 607,
            low: 2
        )
        let baseRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 607, low: 3)
        )
        let leftRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 607, low: 4)
        )
        let rightRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 607, low: 5)
        )
        let mount = try makeMount(
            mountID: mountID,
            databaseID: databaseID
        )
        _ = try await store.upsertDatabaseMount(mount)
        let mergeRequest = try DesignDisjointMergeRequest(
            baseRevision: baseRevision,
            leftRevision: leftRevision,
            rightRevision: rightRevision,
            budget: DesignDisjointMergeBudget(
                maximumFacetComparisonCount: 8,
                maximumAncestryRevisionCount: 12
            )
        )
        let request = XcircuiteFlowCLIDatabaseMergeAssessmentRequest(
            targetMountID: mountID,
            merge: mergeRequest
        )
        let requestPath = root.appending(
            path: "database-merge-assessment.json"
        )
        try JSONEncoder().encode(request).write(
            to: requestPath,
            options: .atomic
        )
        let handle = try DatabaseCandidateCLIHandle(
            databaseID: databaseID,
            subjectScopeID: subjectScopeID,
            baseRevision: baseRevision,
            candidateRevision: leftRevision,
            schemaDigest: try digest("b"),
            dependencyDigest: try digest("c"),
            graphDigest: try digest("d")
        )
        let session = XcircuiteWorkspaceSession(
            mountResolutions: [
                .mounted(XcircuiteResolvedDatabaseMount(
                    mountID: mountID,
                    alias: mount.alias,
                    databaseID: databaseID,
                    exactMainRevision: baseRevision
                )),
            ],
            mounts: [mount],
            providerOrder: [],
            providers: [:],
            handles: [mountID: handle],
            artifactBindings: [],
            artifactAccessor: nil,
            retentionVerifier: nil,
            interfaceVerifier: nil
        )
        let host = DatabaseCandidateCLIHost(
            expectedRoot: root,
            expectedMountID: mountID,
            session: session
        )

        let outputText = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "assess-database-disjoint-merge",
                "--project-root",
                root.path(percentEncoded: false),
                "--request",
                requestPath.path(percentEncoded: false),
            ],
            context: XcircuiteFlowCLIExecutionContext(databaseHost: host)
        )
        let outputData = try #require(outputText.data(using: .utf8))
        let output = try JSONDecoder().decode(
            XcircuiteFlowCLIDatabaseMergeAssessmentOutput.self,
            from: outputData
        )

        #expect(output.schemaVersion == 1)
        #expect(output.targetMountID == mountID)
        guard case .requiresSemanticValidation(let candidate) = output.assessment else {
            Issue.record("The CLI did not return the merge candidate.")
            return
        }
        #expect(candidate.baseRevision == baseRevision)
        #expect(candidate.parentRevisions == [leftRevision, rightRevision])
        #expect(candidate.resourceReport.maximumFacetComparisonCount == 8)
        #expect(candidate.resourceReport.maximumAncestryRevisionCount == 12)
        #expect(await handle.lastMergeRequest() == mergeRequest)
        #expect(await handle.submissionCount() == 0)
        #expect(await session.shutdown() == .alreadyClosed)
    }

    @Test("validated disjoint merge publication reconciles one exact operation")
    func publishesDisjointMergeThroughInjectedHost() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "database-merge-publication-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 608, low: 1)
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: 608,
            low: 2
        )
        let baseRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 608, low: 3)
        )
        let leftRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 608, low: 4)
        )
        let rightRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 608, low: 5)
        )
        let validatedStateRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 608, low: 7)
        )
        let mount = try makeMount(
            mountID: mountID,
            databaseID: databaseID
        )
        _ = try await store.upsertDatabaseMount(mount)
        let schemaDigest = try digest("b")
        let dependencyDigest = try digest("c")
        let graphDigest = try digest("d")
        let validationPayload = Array("validated-merge-state".utf8)
        let validationPayloadDigest = try DesignMutationPlanDigest.payload(
            validationPayload,
            using: SHA256ContentDigester()
        )
        let validationFacetID = try DesignFacetID(rawValue: "logic")
        let validationFacetRoot = try DesignFacetRoot(
            facetID: validationFacetID,
            digest: validationPayloadDigest
        )
        let validationSegment = try DesignMutationPlanSegment(
            id: DesignMutationPlanSegmentID(rawValue: "logic-validation"),
            schemaID: DesignSchemaID(rawValue: "lsi.logic"),
            schemaVersion: .v1,
            adapterVersion: "1.0.0",
            targetFacet: validationFacetID,
            payload: validationPayload,
            payloadDigest: validationPayloadDigest,
            expectedWriteCount: 1
        )
        let validationBudget = try DesignMutationPlanBudget(
            maximumSegmentCount: 1,
            maximumPayloadByteCount: 1_024,
            maximumPreparedWriteCount: 1,
            maximumValidationReadCount: 16
        )
        let validationEvidenceDigest = try digest("e")
        let validationPlanDigest = try DesignMutationPlanDigest.plan(
            databaseID: databaseID,
            baseRevision: leftRevision,
            designSchemaBundleDigest: schemaDigest,
            dependencyRootDigest: dependencyDigest,
            semanticDependencyGraphDigest: graphDigest,
            sourceEvidenceDigest: validationEvidenceDigest,
            budget: validationBudget,
            segments: [validationSegment],
            using: SHA256ContentDigester()
        )
        let validationPlan = DesignMutationPlan(
            databaseID: databaseID,
            baseRevision: leftRevision,
            designSchemaBundleDigest: schemaDigest,
            dependencyRootDigest: dependencyDigest,
            semanticDependencyGraphDigest: graphDigest,
            sourceEvidenceDigest: validationEvidenceDigest,
            budget: validationBudget,
            segments: [validationSegment],
            planDigest: validationPlanDigest
        )
        let validationOperationID = try DesignDatabaseOperationID(
            rawValue: "validate-disjoint-merge"
        )
        let validatedStateCommit = DesignCommitSubmission(
            operationID: validationOperationID,
            plan: validationPlan,
            requestDigest: try DesignMutationPlanDigest.request(
                operationID: validationOperationID,
                planDigest: validationPlanDigest,
                using: SHA256ContentDigester()
            )
        )
        let candidate = try DesignDisjointMergeCandidate(
            baseRevision: baseRevision,
            parentRevisions: [leftRevision, rightRevision],
            designSchemaBundleDigest: schemaDigest,
            dependencyRootDigest: dependencyDigest,
            semanticDependencyGraphDigest: graphDigest,
            facetRoots: [validationFacetRoot],
            leftChangedFacetIDs: [validationFacetID],
            rightChangedFacetIDs: [],
            semanticValidationRequirements: [
                DesignDisjointMergeSemanticValidationRequirement(
                    kind: .crossFacetComposite,
                    facetIDs: [validationFacetID]
                ),
            ],
            resourceReport: DesignDisjointMergeResourceReport(
                facetComparisonCount: 0,
                ancestryRevisionReadCount: 3,
                maximumFacetComparisonCount: 8,
                maximumAncestryRevisionCount: 12
            )
        )
        let operationID = try DesignDatabaseOperationID(
            rawValue: "publish-disjoint-merge"
        )
        let publicationBudget = try DesignDisjointMergePublicationBudget(
            maximumProjectionCount: 8,
            maximumPhysicalIdentityCount: 64
        )
        let requestDigest = try DesignDisjointMergePublicationDigest.request(
            operationID: operationID,
            candidate: candidate,
            validatedStateRevision: validatedStateRevision,
            validatedStateCommit: validatedStateCommit,
            budget: publicationBudget,
            using: SHA256ContentDigester()
        )
        let submission = try DesignDisjointMergePublicationSubmission(
            operationID: operationID,
            candidate: candidate,
            validatedStateRevision: validatedStateRevision,
            validatedStateCommit: validatedStateCommit,
            budget: publicationBudget,
            requestDigest: requestDigest
        )
        let request = XcircuiteFlowCLIDatabaseMergePublicationRequest(
            targetMountID: mountID,
            submission: submission
        )
        let requestPath = root.appending(
            path: "database-merge-publication.json"
        )
        try JSONEncoder().encode(request).write(
            to: requestPath,
            options: .atomic
        )
        let handle = try DatabaseCandidateCLIHandle(
            databaseID: databaseID,
            subjectScopeID: subjectScopeID,
            baseRevision: baseRevision,
            candidateRevision: leftRevision,
            schemaDigest: schemaDigest,
            dependencyDigest: dependencyDigest,
            graphDigest: graphDigest
        )
        let session = XcircuiteWorkspaceSession(
            mountResolutions: [
                .mounted(XcircuiteResolvedDatabaseMount(
                    mountID: mountID,
                    alias: mount.alias,
                    databaseID: databaseID,
                    exactMainRevision: baseRevision
                )),
            ],
            mounts: [mount],
            providerOrder: [],
            providers: [:],
            handles: [mountID: handle],
            artifactBindings: [],
            artifactAccessor: nil,
            retentionVerifier: nil,
            interfaceVerifier: nil
        )
        let host = DatabaseCandidateCLIHost(
            expectedRoot: root,
            expectedMountID: mountID,
            session: session
        )

        let outputText = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "publish-database-disjoint-merge",
                "--project-root",
                root.path(percentEncoded: false),
                "--request",
                requestPath.path(percentEncoded: false),
            ],
            context: XcircuiteFlowCLIExecutionContext(databaseHost: host)
        )
        let output = try JSONDecoder().decode(
            XcircuiteFlowCLIDatabaseMergePublicationOutput.self,
            from: try #require(outputText.data(using: .utf8))
        )

        #expect(output.targetMountID == mountID)
        guard case .outcomeUnknown(let unknown) = output.initialResult,
              case .published(let receipt) = output.status else {
            Issue.record("The CLI did not reconcile the unknown merge publication.")
            return
        }
        #expect(unknown.operation == receipt.operation)
        #expect(unknown.requestDigest == receipt.requestDigest)
        #expect(receipt.baseRevision == baseRevision)
        #expect(receipt.parentRevisions == candidate.parentRevisions)
        #expect(receipt.validatedStateRevision == validatedStateRevision)
        #expect(receipt.validatedStateCommitOperation.operationID
            == validatedStateCommit.operationID)
        #expect(receipt.validatedStateCommitRequestDigest
            == validatedStateCommit.requestDigest)
        #expect(receipt.validatedStatePlanDigest
            == validatedStateCommit.plan.planDigest)
        #expect(await handle.mergePublicationCount() == 1)
        #expect(await handle.mergePublicationStatusCount() == 1)
        #expect(await handle.lastMergePublication() == submission)
        #expect(await session.shutdown() == .alreadyClosed)
    }

    @Test("retention lifecycle reconciles unknown outcomes without reissue")
    func managesRetentionLifecycleThroughInjectedHost() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "database-retention-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 609, low: 1)
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: 609,
            low: 2
        )
        let revision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 609, low: 3)
        )
        let mount = try makeMount(
            mountID: mountID,
            databaseID: databaseID,
            requestedAuthorization: [
                .read,
                .retain,
                .inspectOwnOperationOutcome,
            ]
        )
        _ = try await store.upsertDatabaseMount(mount)
        let handle = try DatabaseCandidateCLIHandle(
            databaseID: databaseID,
            subjectScopeID: subjectScopeID,
            baseRevision: revision,
            candidateRevision: revision,
            schemaDigest: try digest("f"),
            dependencyDigest: try digest("0"),
            graphDigest: try digest("1"),
            grants: [
                .read,
                .retain,
                .inspectOwnOperationOutcome,
            ],
            retentionBehavior: .unknownThenApplied
        )
        func makeSession() -> XcircuiteWorkspaceSession {
            XcircuiteWorkspaceSession(
                mountResolutions: [
                    .mounted(XcircuiteResolvedDatabaseMount(
                        mountID: mountID,
                        alias: mount.alias,
                        databaseID: databaseID,
                        exactMainRevision: revision
                    )),
                ],
                mounts: [mount],
                providerOrder: [],
                providers: [:],
                handles: [mountID: handle],
                artifactBindings: [],
                artifactAccessor: nil,
                retentionVerifier: nil,
                interfaceVerifier: nil
            )
        }

        let claimID = try DesignRevisionRetentionID(rawValue: "release-bundle")
        let retainOperationID = try DesignDatabaseOperationID(
            rawValue: "retain-release-bundle"
        )
        let reason = try DesignRevisionRetentionReason(
            rawValue: "release-bundle"
        )
        let evidenceDigest = try digest("2")
        let retainDigest = try DesignRevisionRetentionDigest.retainingRequest(
            operationID: retainOperationID,
            claimID: claimID,
            revision: revision,
            reason: reason,
            evidenceDigest: evidenceDigest,
            using: SHA256ContentDigester()
        )
        let retention = DesignRevisionRetentionRequest(
            operationID: retainOperationID,
            claimID: claimID,
            revision: revision,
            reason: reason,
            evidenceDigest: evidenceDigest,
            requestDigest: retainDigest
        )
        let retainRequestPath = root.appending(path: "retain.json")
        try JSONEncoder().encode(
            XcircuiteFlowCLIDatabaseRetentionRequest(
                targetMountID: mountID,
                retention: retention
            )
        ).write(to: retainRequestPath, options: .atomic)
        let retainSession = makeSession()
        let retainOutputText = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "retain-database-revision",
                "--project-root",
                root.path(percentEncoded: false),
                "--request",
                retainRequestPath.path(percentEncoded: false),
            ],
            context: XcircuiteFlowCLIExecutionContext(
                databaseHost: DatabaseCandidateCLIHost(
                    expectedRoot: root,
                    expectedMountID: mountID,
                    session: retainSession
                )
            )
        )
        let retainOutput = try JSONDecoder().decode(
            XcircuiteFlowCLIDatabaseRetentionExecutionOutput.self,
            from: try #require(retainOutputText.data(using: .utf8))
        )
        #expect(retainOutput.execution.operationKind == .retain)
        guard case .outcomeUnknown = retainOutput.execution.initialSubmission,
              case .applied(let activeReceipt) = retainOutput.execution.status else {
            Issue.record("The retain command did not reconcile its unknown outcome.")
            return
        }
        #expect(activeReceipt.state == .active)
        #expect(activeReceipt.generation == 1)
        let activeClaim = try #require(try await handle.currentRetentionClaim(claimID: claimID))
        #expect(activeClaim.state == .active)
        #expect(activeClaim.revision == revision)
        #expect(activeClaim.generation == activeReceipt.generation)
        #expect(activeClaim.reason == reason)
        #expect(activeClaim.evidenceDigest == evidenceDigest)
        #expect(retainOutput.execution.reconciliationCheckCount == 1)
        #expect(await retainSession.shutdown() == .alreadyClosed)

        let releaseOperationID = try DesignDatabaseOperationID(
            rawValue: "release-release-bundle"
        )
        let releaseDigest = try DesignRevisionRetentionDigest.releasingRequest(
            operationID: releaseOperationID,
            claimID: claimID,
            expectedRevision: revision,
            expectedGeneration: activeReceipt.generation,
            using: SHA256ContentDigester()
        )
        let release = DesignRevisionRetentionReleaseRequest(
            operationID: releaseOperationID,
            claimID: claimID,
            expectedRevision: revision,
            expectedGeneration: activeReceipt.generation,
            requestDigest: releaseDigest
        )
        let releaseRequestPath = root.appending(path: "release-retention.json")
        try JSONEncoder().encode(
            XcircuiteFlowCLIDatabaseRetentionReleaseRequest(
                targetMountID: mountID,
                release: release
            )
        ).write(to: releaseRequestPath, options: .atomic)
        let releaseSession = makeSession()
        let releaseOutputText = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "release-database-retention",
                "--project-root",
                root.path(percentEncoded: false),
                "--request",
                releaseRequestPath.path(percentEncoded: false),
            ],
            context: XcircuiteFlowCLIExecutionContext(
                databaseHost: DatabaseCandidateCLIHost(
                    expectedRoot: root,
                    expectedMountID: mountID,
                    session: releaseSession
                )
            )
        )
        let releaseOutput = try JSONDecoder().decode(
            XcircuiteFlowCLIDatabaseRetentionExecutionOutput.self,
            from: try #require(releaseOutputText.data(using: .utf8))
        )
        #expect(releaseOutput.execution.operationKind == .release)
        guard case .outcomeUnknown = releaseOutput.execution.initialSubmission,
              case .applied(let releasedReceipt) = releaseOutput.execution.status else {
            Issue.record("The release command did not reconcile its unknown outcome.")
            return
        }
        #expect(releasedReceipt.state == .released)
        #expect(releasedReceipt.generation == 2)
        let releasedClaim = try #require(try await handle.currentRetentionClaim(claimID: claimID))
        #expect(releasedClaim.state == .released)
        #expect(releasedClaim.revision == activeClaim.revision)
        #expect(releasedClaim.generation == releasedReceipt.generation)
        #expect(releasedClaim.reason == activeClaim.reason)
        #expect(releasedClaim.evidenceDigest == activeClaim.evidenceDigest)
        #expect(releaseOutput.execution.reconciliationCheckCount == 1)
        #expect(await releaseSession.shutdown() == .alreadyClosed)

        let statusRequestPath = root.appending(path: "retention-status.json")
        try JSONEncoder().encode(
            XcircuiteFlowCLIDatabaseRetentionStatusRequest(
                targetMountID: mountID,
                operation: releasedReceipt.operation,
                requestDigest: releaseDigest
            )
        ).write(to: statusRequestPath, options: .atomic)
        let statusSession = makeSession()
        let statusOutputText = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "inspect-database-retention",
                "--project-root",
                root.path(percentEncoded: false),
                "--request",
                statusRequestPath.path(percentEncoded: false),
            ],
            context: XcircuiteFlowCLIExecutionContext(
                databaseHost: DatabaseCandidateCLIHost(
                    expectedRoot: root,
                    expectedMountID: mountID,
                    session: statusSession
                )
            )
        )
        let statusOutput = try JSONDecoder().decode(
            XcircuiteFlowCLIDatabaseRetentionStatusOutput.self,
            from: try #require(statusOutputText.data(using: .utf8))
        )
        #expect(statusOutput.status == .applied(releasedReceipt))
        #expect(await handle.retentionSubmissionCount() == 2)
        #expect(await handle.retentionStatusCheckCount() == 3)
        #expect(await handle.submissionCount() == 0)
        #expect(await statusSession.shutdown() == .alreadyClosed)
    }

    @Test("disjoint merge assessment requires an authenticated host")
    func rejectsMergeAssessmentWithoutHost() async {
        do {
            _ = try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "assess-database-disjoint-merge",
                    "--project-root",
                    "/tmp/unopened-xcircuite-project",
                    "--request",
                    "/tmp/unopened-xcircuite-merge-request.json",
                ],
                context: .unavailable
            )
            Issue.record("The CLI accepted a merge assessment without a host.")
        } catch XcircuiteFlowCLIError.databaseMergeAssessmentUnavailable {
            return
        } catch {
            Issue.record("The CLI returned the wrong typed failure: \(error)")
        }
    }

    @Test("canonical export registry covers every P0 domain exactly once")
    func canonicalExportRegistryCoversEveryP0Domain() throws {
        let registry = try XcircuiteDesignExportRegistry.canonical()

        #expect(registry.exporterKeys == [
            "circuit.canonical-json",
            "dft.canonical-json",
            "layout.canonical-json",
            "logic.canonical-json",
            "parasitic.canonical-json",
            "pdk.canonical-json",
            "physical.canonical-json",
            "standard-cell-library.canonical-json",
            "timing.canonical-json",
        ])

        do {
            _ = try XcircuiteDesignExportRegistry(exporters: [
                XcircuiteLogicDesignExporter(),
                XcircuiteLogicDesignExporter(),
            ])
            Issue.record("The registry accepted duplicate exporter keys.")
        } catch let error {
            #expect(error == .duplicateExporterKey("logic.canonical-json"))
        }
    }

    @Test("canonical export content carries exact identity and state")
    func canonicalExportContentIsSelfDescribing() throws {
        let databaseID = try DesignDatabaseID(high: 612, low: 1)
        let revision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 612, low: 2)
        )
        let snapshot = try DatabaseCandidateCLISnapshot(
            revision: revision,
            schemaDigest: try digest("7"),
            dependencyDigest: try digest("8"),
            graphDigest: try digest("9"),
            queryBehavior: .projectionUnavailable
        )
        let product = try XcircuiteCanonicalDesignExportEncoder.makeProduct(
            exporterKey: "test.canonical-json",
            documentSchemaID: "test.design-export.v1",
            snapshot: snapshot,
            state: .invalidated,
            payload: ["status": "stale"]
        )
        let document = try JSONDecoder().decode(
            XcircuiteCanonicalDesignExportDocument<[String: String]>.self,
            from: product.content
        )

        #expect(document.exporterKey == product.exporterKey)
        #expect(document.documentSchemaID == product.documentSchemaID)
        #expect(document.revision == revision)
        #expect(document.state == .invalidated)
        #expect(document.payload == ["status": "stale"])
    }

    @Test("exact revision export retains one registered canonical artifact")
    func exportsExactRevisionThroughInjectedHost() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "database-export-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "database-export-cli-run"
        _ = try await prepareTestRun(runID: runID, store: store)
        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 610, low: 1)
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: 610,
            low: 2
        )
        let revision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 610, low: 3)
        )
        let mount = try makeMount(
            mountID: mountID,
            databaseID: databaseID,
            requestedAuthorization: [.read]
        )
        _ = try await store.upsertDatabaseMount(mount)
        let budget = try XcircuiteDesignExportBudget(
            maximumPageCount: 3,
            pageFetchLimit: 2
        )
        let request = XcircuiteFlowCLIDesignExportRequest(
            runID: runID,
            targetMountID: mountID,
            revision: revision,
            exporterKey: DatabaseCLITestDesignExporter.exporterKey,
            budget: budget
        )
        let requestPath = root.appending(path: "database-export.json")
        try JSONEncoder().encode(request).write(
            to: requestPath,
            options: .atomic
        )
        let handle = try DatabaseCandidateCLIHandle(
            databaseID: databaseID,
            subjectScopeID: subjectScopeID,
            baseRevision: revision,
            candidateRevision: revision,
            schemaDigest: try digest("1"),
            dependencyDigest: try digest("2"),
            graphDigest: try digest("3"),
            grants: [.read]
        )
        let session = XcircuiteWorkspaceSession(
            mountResolutions: [
                .mounted(XcircuiteResolvedDatabaseMount(
                    mountID: mountID,
                    alias: mount.alias,
                    databaseID: databaseID,
                    exactMainRevision: revision
                )),
            ],
            mounts: [mount],
            providerOrder: [],
            providers: [:],
            handles: [mountID: handle],
            artifactBindings: [],
            artifactAccessor: nil,
            retentionVerifier: nil,
            interfaceVerifier: nil
        )
        let host = DatabaseCandidateCLIHost(
            expectedRoot: root,
            expectedMountID: mountID,
            session: session
        )
        let registry = try XcircuiteDesignExportRegistry(exporters: [
            DatabaseCLITestDesignExporter(
                returnedRevision: revision,
                expectedBudget: budget
            ),
        ])

        let outputText = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "export-database-revision",
                "--project-root",
                root.path(percentEncoded: false),
                "--request",
                requestPath.path(percentEncoded: false),
            ],
            context: XcircuiteFlowCLIExecutionContext(
                databaseHost: host,
                designExportRegistry: registry
            )
        )
        let output = try JSONDecoder().decode(
            XcircuiteFlowCLIDesignExportOutput.self,
            from: try #require(outputText.data(using: .utf8))
        )

        #expect(output.schemaVersion == 1)
        #expect(output.runID == runID)
        #expect(output.targetMountID == mountID)
        #expect(output.export.exporterKey == DatabaseCLITestDesignExporter.exporterKey)
        #expect(output.export.documentSchemaID == DatabaseCLITestDesignExporter.documentSchemaID)
        #expect(output.export.revision == revision)
        #expect(output.export.state == .present)
        _ = try await store.verify(output.export.artifact)
        let document = try await store.readJSON(
            DatabaseCLITestExportDocument.self,
            from: output.export.artifact
        )
        #expect(document.revision == revision)
        #expect(document.maximumPageCount == budget.maximumPageCount)
        #expect(document.pageFetchLimit == budget.pageFetchLimit)
        let runManifest = try await store.loadRunManifest(runID: runID)
        #expect(runManifest.artifacts.contains(output.export.artifact))
        #expect(await handle.submissionCount() == 0)
        #expect(await session.shutdown() == .alreadyClosed)
    }

    @Test("exporter cannot replace the exact requested revision")
    func rejectsExportedRevisionMismatchWithoutRetainingArtifact() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "database-export-mismatch-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "database-export-mismatch-cli-run"
        _ = try await prepareTestRun(runID: runID, store: store)
        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 611, low: 1)
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: 611,
            low: 2
        )
        let revision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 611, low: 3)
        )
        let replacedRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 611, low: 4)
        )
        let mount = try makeMount(
            mountID: mountID,
            databaseID: databaseID,
            requestedAuthorization: [.read]
        )
        _ = try await store.upsertDatabaseMount(mount)
        let budget = try XcircuiteDesignExportBudget(
            maximumPageCount: 3,
            pageFetchLimit: 2
        )
        let request = XcircuiteFlowCLIDesignExportRequest(
            runID: runID,
            targetMountID: mountID,
            revision: revision,
            exporterKey: DatabaseCLITestDesignExporter.exporterKey,
            budget: budget
        )
        let requestPath = root.appending(
            path: "database-export-mismatch.json"
        )
        try JSONEncoder().encode(request).write(
            to: requestPath,
            options: .atomic
        )
        let handle = try DatabaseCandidateCLIHandle(
            databaseID: databaseID,
            subjectScopeID: subjectScopeID,
            baseRevision: revision,
            candidateRevision: revision,
            schemaDigest: try digest("4"),
            dependencyDigest: try digest("5"),
            graphDigest: try digest("6"),
            grants: [.read]
        )
        let session = XcircuiteWorkspaceSession(
            mountResolutions: [
                .mounted(XcircuiteResolvedDatabaseMount(
                    mountID: mountID,
                    alias: mount.alias,
                    databaseID: databaseID,
                    exactMainRevision: revision
                )),
            ],
            mounts: [mount],
            providerOrder: [],
            providers: [:],
            handles: [mountID: handle],
            artifactBindings: [],
            artifactAccessor: nil,
            retentionVerifier: nil,
            interfaceVerifier: nil
        )
        let host = DatabaseCandidateCLIHost(
            expectedRoot: root,
            expectedMountID: mountID,
            session: session
        )
        let registry = try XcircuiteDesignExportRegistry(exporters: [
            DatabaseCLITestDesignExporter(
                returnedRevision: replacedRevision,
                expectedBudget: budget
            ),
        ])

        do {
            _ = try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "export-database-revision",
                    "--project-root",
                    root.path(percentEncoded: false),
                    "--request",
                    requestPath.path(percentEncoded: false),
                ],
                context: XcircuiteFlowCLIExecutionContext(
                    databaseHost: host,
                    designExportRegistry: registry
                )
            )
            Issue.record("The CLI accepted an export for another revision.")
        } catch XcircuiteFlowCLIError.databaseExportFailed(let reason) {
            #expect(reason.contains("outside its exact registration or revision"))
        }

        let runManifest = try await store.loadRunManifest(runID: runID)
        #expect(runManifest.artifacts.isEmpty)
        #expect(await handle.submissionCount() == 0)
        #expect(await session.shutdown() == .alreadyClosed)
    }

    @Test("authorized candidate promotion uses policy artifacts and exact CAS")
    func promotesCandidateReferenceThroughInjectedHost() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "candidate-promotion-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "candidate-promotion-cli-run"
        _ = try await prepareTestRun(runID: runID, store: store)

        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 606, low: 1)
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: 606,
            low: 2
        )
        let baseRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 606, low: 3)
        )
        let candidateRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 606, low: 4)
        )
        let graphDigest = try digest("b")
        let mount = try makeMount(
            mountID: mountID,
            databaseID: databaseID,
            requestedAuthorization: [
                .read,
                .promoteReference,
                .inspectOwnOperationOutcome,
            ]
        )
        _ = try await store.upsertDatabaseMount(mount)

        let commitArtifact = try await store.persistArtifact(
            content: Data("{}".utf8),
            logicalID: "candidate-commit-receipt",
            relativePath: try ArtifactRelativePath(segments: [
                ".xcircuite",
                "runs",
                runID,
                "database-candidates",
                "commit-receipt.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            ),
            runID: runID,
            producer: nil,
            mode: .immutable
        )
        let verificationArtifact = try await store.persistArtifact(
            content: Data("{}".utf8),
            logicalID: "candidate-verification-result",
            relativePath: try ArtifactRelativePath(segments: [
                ".xcircuite",
                "runs",
                runID,
                "database-candidates",
                "verification-result.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            ),
            runID: runID,
            producer: nil,
            mode: .immutable
        )
        let stageEvidence = FlowCandidateStageEvidence(
            stageID: "drc.native",
            candidateRevision: candidateRevision,
            semanticGraphDigest: graphDigest,
            result: verificationArtifact.reference,
            rawEvidence: [],
            status: .succeeded
        )
        let evidence = try FlowCandidateEvidenceBinding.contentAddressed(
            runID: runID,
            baseRevision: baseRevision,
            candidateRevision: candidateRevision,
            semanticGraphDigest: graphDigest,
            resolutionEvidenceDigest: try digest("c"),
            mutationPlanDigest: try digest("d"),
            commitReceipt: commitArtifact.reference,
            stageEvidence: [stageEvidence]
        )
        let evidenceArtifact = try await store.persistArtifact(
            content: try JSONEncoder().encode(evidence),
            logicalID: "candidate-evidence-binding",
            relativePath: try ArtifactRelativePath(segments: [
                ".xcircuite",
                "runs",
                runID,
                "database-candidates",
                "candidate-evidence.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            ),
            runID: runID,
            producer: nil,
            mode: .immutable
        )
        let revisionDiff = DesignRevisionDiff(
            fromRevision: baseRevision,
            toRevision: candidateRevision,
            stateChanged: true,
            schemaChanged: false,
            dependencyRootChanged: false,
            semanticDependencyGraphChanged: false,
            facetChanges: [],
            resourceReport: DesignRevisionDiffResourceReport(
                facetComparisonCount: 0,
                maximumFacetComparisonCount: 1
            )
        )
        let designDiffArtifact = try await store.persistArtifact(
            content: try JSONEncoder().encode(revisionDiff),
            logicalID: "candidate-design-revision-diff",
            relativePath: try ArtifactRelativePath(segments: [
                ".xcircuite",
                "runs",
                runID,
                "database-candidates",
                "candidate-design-revision-diff.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .designDiff,
                format: .json
            ),
            runID: runID,
            producer: nil,
            mode: .immutable
        )
        let decisionTime = Date()
        let approval = FlowApprovalRecord(
            runID: runID,
            stageID: "candidate-promotion-review",
            verdict: .approved,
            reviewer: "candidate-promotion-cli-reviewer",
            reviewerKind: .human,
            createdAt: decisionTime.addingTimeInterval(-1),
            evidence: FlowApprovalEvidenceBinding(
                plan: commitArtifact,
                stageResult: evidenceArtifact,
                designDiff: designDiffArtifact
            )
        )
        let approvalArtifact = try await persistApprovalArtifact(
            approval,
            commitExecutionArtifact: commitArtifact,
            verificationArtifact: evidenceArtifact,
            designDiffArtifact: designDiffArtifact,
            using: store
        )
        let promotionRequest = FlowCandidatePromotionRequest(
            evidenceBinding: evidence,
            evidenceBindingArtifact: evidenceArtifact,
            designDiffArtifact: designDiffArtifact,
            approvalArtifacts: [approvalArtifact],
            targetReferenceName: "main",
            expectedGeneration: 7,
            expectedRevision: baseRevision
        )
        let authorizer = DefaultFlowCandidatePromotionAuthorizer(
            reader: store,
            policy: try FlowCandidatePromotionPolicy(
                policyID: "candidate-promotion-cli-policy",
                policyVersion: "1",
                requiredStageIDs: ["drc.native"],
                approvalStageID: approval.stageID
            ),
            currentDate: { decisionTime }
        )
        let decision = try await authorizer.decidePromotion(promotionRequest)
        let authorization = try await authorizer.issuePromotionAuthorization(
            for: decision,
            request: promotionRequest
        )
        let policyArtifacts = try await XcircuiteCandidatePromotionPolicyArtifactStore(
            workspaceStore: store
        ).persist(
            decision: decision,
            authorization: authorization,
            request: promotionRequest,
            at: decisionTime
        )
        let commandRequest = XcircuiteFlowCLICandidatePromotionRequest(
            targetMountID: mountID,
            operationID: try DesignDatabaseOperationID(
                rawValue: "candidate-promotion-cli-cas"
            ),
            promotionRequest: promotionRequest,
            policyArtifacts: policyArtifacts
        )
        let requestPath = root.appending(path: "candidate-promotion.json")
        try JSONEncoder().encode(commandRequest).write(
            to: requestPath,
            options: .atomic
        )

        let handle = try DatabaseCandidateCLIHandle(
            databaseID: databaseID,
            subjectScopeID: subjectScopeID,
            baseRevision: baseRevision,
            candidateRevision: candidateRevision,
            schemaDigest: try digest("e"),
            dependencyDigest: try digest("f"),
            graphDigest: graphDigest,
            grants: [
                .read,
                .promoteReference,
                .inspectOwnOperationOutcome,
            ]
        )
        let session = XcircuiteWorkspaceSession(
            mountResolutions: [
                .mounted(XcircuiteResolvedDatabaseMount(
                    mountID: mountID,
                    alias: mount.alias,
                    databaseID: databaseID,
                    exactMainRevision: baseRevision
                )),
            ],
            mounts: [mount],
            providerOrder: [],
            providers: [:],
            handles: [mountID: handle],
            artifactBindings: [],
            artifactAccessor: nil,
            retentionVerifier: nil,
            interfaceVerifier: nil
        )
        let host = DatabaseCandidateCLIHost(
            expectedRoot: root,
            expectedMountID: mountID,
            session: session
        )

        let unretainedDecision = try await store.persistProjectArtifact(
            content: try JSONEncoder().encode(decision),
            logicalID: "unretained-candidate-promotion-decision",
            relativePath: try ArtifactRelativePath(segments: [
                "inputs",
                "unretained-candidate-promotion-decision.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .report,
                format: .json
            ),
            mode: .immutable
        )
        let unretainedRequest = XcircuiteFlowCLICandidatePromotionRequest(
            targetMountID: mountID,
            operationID: commandRequest.operationID,
            promotionRequest: promotionRequest,
            policyArtifacts: XcircuiteCandidatePromotionPolicyArtifacts(
                decision: unretainedDecision,
                authorization: policyArtifacts.authorization
            )
        )
        let unretainedRequestPath = root.appending(
            path: "unretained-candidate-promotion.json"
        )
        try JSONEncoder().encode(unretainedRequest).write(
            to: unretainedRequestPath,
            options: .atomic
        )
        await #expect(throws: XcircuiteFlowCLIError.self) {
            _ = try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "promote-candidate-reference",
                    "--project-root",
                    root.path(percentEncoded: false),
                    "--request",
                    unretainedRequestPath.path(percentEncoded: false),
                ],
                context: XcircuiteFlowCLIExecutionContext(databaseHost: host)
            )
        }
        #expect(await handle.referenceUpdateCount() == 0)

        let outputText = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "promote-candidate-reference",
                "--project-root",
                root.path(percentEncoded: false),
                "--request",
                requestPath.path(percentEncoded: false),
            ],
            context: XcircuiteFlowCLIExecutionContext(databaseHost: host)
        )
        let output = try JSONDecoder().decode(
            XcircuiteFlowCLICandidatePromotionOutput.self,
            from: try #require(outputText.data(using: .utf8))
        )

        #expect(output.schemaVersion == 1)
        #expect(output.targetMountID == mountID)
        guard case .applied(let receipt) = output.execution.record.status else {
            Issue.record("Expected an applied candidate reference promotion.")
            return
        }
        #expect(receipt.currentRevision == candidateRevision)
        #expect(receipt.previousRevision == baseRevision)
        #expect(receipt.generation == 8)
        #expect(await handle.referenceUpdateCount() == 1)
        #expect(
            try await store.readJSON(
                XcircuiteCandidatePromotionRecord.self,
                from: output.execution.artifact
            ) == output.execution.record
        )
        #expect(await session.shutdown() == .alreadyClosed)

        let terminalRequest = XcircuiteFlowCLICandidatePromotionReconciliationRequest(
            targetMountID: mountID,
            priorPromotionArtifact: output.execution.artifact,
            authorizationArtifact: policyArtifacts.authorization
        )
        let terminalRequestPath = root.appending(
            path: "terminal-candidate-promotion-reconciliation.json"
        )
        try JSONEncoder().encode(terminalRequest).write(
            to: terminalRequestPath,
            options: .atomic
        )
        let terminalSession = XcircuiteWorkspaceSession(
            mountResolutions: [
                .mounted(XcircuiteResolvedDatabaseMount(
                    mountID: mountID,
                    alias: mount.alias,
                    databaseID: databaseID,
                    exactMainRevision: candidateRevision
                )),
            ],
            mounts: [mount],
            providerOrder: [],
            providers: [:],
            handles: [mountID: handle],
            artifactBindings: [],
            artifactAccessor: nil,
            retentionVerifier: nil,
            interfaceVerifier: nil
        )
        do {
            _ = try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "reconcile-candidate-reference-promotion",
                    "--project-root",
                    root.path(percentEncoded: false),
                    "--request",
                    terminalRequestPath.path(percentEncoded: false),
                ],
                context: XcircuiteFlowCLIExecutionContext(
                    databaseHost: DatabaseCandidateCLIHost(
                        expectedRoot: root,
                        expectedMountID: mountID,
                        session: terminalSession
                    )
                )
            )
            Issue.record("A terminal promotion record was reconciled again.")
        } catch XcircuiteFlowCLIError.candidatePromotionFailed(let reason) {
            #expect(reason.contains("outcomeUnknown"))
        } catch {
            Issue.record("Unexpected terminal reconciliation error: \(error)")
        }
        #expect(await handle.referenceUpdateCount() == 1)
        #expect(await handle.referenceStatusCheckCount() == 0)
        #expect(await terminalSession.shutdown() == .closed)

        let unknown = DesignReferenceUpdateUnknown(
            operation: output.execution.record.operation,
            requestDigest: output.execution.record.requestDigest
        )
        let priorUnknownRecord = XcircuiteCandidatePromotionRecord(
            runID: runID,
            authorization: authorization,
            operation: output.execution.record.operation,
            requestDigest: output.execution.record.requestDigest,
            initialResult: .outcomeUnknown(unknown),
            status: .outcomeUnknown(unknown),
            reconciliationCheckCount: 3,
            recordedAt: decisionTime
        )
        let priorUnknownArtifact = try await store.persistCandidatePromotion(
            priorUnknownRecord
        )
        let reconciliationRequest =
            XcircuiteFlowCLICandidatePromotionReconciliationRequest(
                targetMountID: mountID,
                priorPromotionArtifact: priorUnknownArtifact,
                authorizationArtifact: policyArtifacts.authorization
            )
        let reconciliationRequestPath = root.appending(
            path: "candidate-promotion-reconciliation.json"
        )
        try JSONEncoder().encode(reconciliationRequest).write(
            to: reconciliationRequestPath,
            options: .atomic
        )
        let reconciliationSession = XcircuiteWorkspaceSession(
            mountResolutions: [
                .mounted(XcircuiteResolvedDatabaseMount(
                    mountID: mountID,
                    alias: mount.alias,
                    databaseID: databaseID,
                    exactMainRevision: candidateRevision
                )),
            ],
            mounts: [mount],
            providerOrder: [],
            providers: [:],
            handles: [mountID: handle],
            artifactBindings: [],
            artifactAccessor: nil,
            retentionVerifier: nil,
            interfaceVerifier: nil
        )
        let reconciliationText = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "reconcile-candidate-reference-promotion",
                "--project-root",
                root.path(percentEncoded: false),
                "--request",
                reconciliationRequestPath.path(percentEncoded: false),
            ],
            context: XcircuiteFlowCLIExecutionContext(
                databaseHost: DatabaseCandidateCLIHost(
                    expectedRoot: root,
                    expectedMountID: mountID,
                    session: reconciliationSession
                )
            )
        )
        let reconciliationOutput = try JSONDecoder().decode(
            XcircuiteFlowCLICandidatePromotionOutput.self,
            from: try #require(reconciliationText.data(using: .utf8))
        )
        guard case .outcomeUnknown
                = reconciliationOutput.execution.record.initialResult,
              case .applied(let reconciledReceipt)
                = reconciliationOutput.execution.record.status else {
            Issue.record("The unknown promotion was not reconciled to applied.")
            return
        }
        #expect(reconciledReceipt.currentRevision == candidateRevision)
        #expect(await handle.referenceUpdateCount() == 1)
        #expect(await handle.referenceStatusCheckCount() == 1)
        #expect(
            try await store.readJSON(
                XcircuiteCandidatePromotionRecord.self,
                from: reconciliationOutput.execution.artifact
            ) == reconciliationOutput.execution.record
        )
        #expect(await reconciliationSession.shutdown() == .alreadyClosed)
    }

    @Test("injected host executes one exact canonical candidate")
    func executesExactCandidateThroughInjectedHost() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "database-candidate-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "database-candidate-cli-run"
        _ = try await prepareTestRun(runID: runID, store: store)

        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 603, low: 1)
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: 603,
            low: 2
        )
        let baseRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 603, low: 3)
        )
        let candidateRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 603, low: 4)
        )
        let dependencyDigest = try digest("1")
        let graphDigest = try digest("2")
        let schemaDigest = try digest("3")
        let operationID = try DesignDatabaseOperationID(
            rawValue: "database-candidate-cli-commit"
        )

        let mount = try makeMount(
            mountID: mountID,
            databaseID: databaseID
        )
        _ = try await store.upsertDatabaseMount(mount)

        let design = RTLDesign(
            topModuleName: "top",
            modules: [RTLModule(id: "module-top", name: "top")]
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let rtlData = try encoder.encode(design)
        let rtlArtifact = try await store.persistProjectArtifact(
            content: rtlData,
            logicalID: "canonical-rtl",
            relativePath: ArtifactRelativePath(segments: [
                "inputs",
                "canonical-rtl.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .rtl,
                format: .json
            ),
            mode: .immutable
        )
        let problemArtifact = try await store.persistArtifact(
            content: Data("{}".utf8),
            logicalID: "planning-problem",
            relativePath: ArtifactRelativePath(segments: [
                ".xcircuite",
                "runs",
                runID,
                "planning",
                "problem.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            ),
            runID: runID,
            producer: nil,
            mode: .immutable
        )

        let runtimeSpec = XcircuiteFlowRuntimeSpec(executors: [
            .rtlVerification(.init(
                analysis: .lint,
                rtlInput: .path("inputs/top.sv"),
                pdkInput: .path("inputs/pdk.json"),
                topModuleName: "top"
            )),
            .logicSynthesis(.init(
                requestPath: "inputs/synthesis-request.json"
            )),
        ])
        try runtimeSpec.validate(projectRoot: root)
        let registry = try runtimeSpec.makeOperationRegistry(
            mutationInputReader: store
        )
        let operationKey = XcircuiteCanonicalMutationRegistrations.operationKey(
            for: try DesignFacetID(rawValue: "logic.rtl")
        )
        let registration = try #require(
            registry.mutationRegistration(for: operationKey)
        )
        #expect(registry.isCandidateMutationExecutable(operationKey))

        let problemReference = XcircuitePlanningReference(
            refID: "planning-problem",
            kind: "planning-problem",
            artifactID: problemArtifact.reference.id.description
        )
        let mutationReference = XcircuitePlanningReference(
            refID: "canonical-rtl-input",
            kind: registration.inputSchemaID,
            artifactID: rtlArtifact.reference.id.description
        )
        let candidatePlan = XcircuiteCandidatePlan(
            planID: "database-candidate-cli-plan",
            problemID: "database-candidate-cli-problem",
            runID: runID,
            sourceProblemRef: problemReference,
            sourceReferences: [problemReference, mutationReference],
            mutationInputArtifact: rtlArtifact,
            editScope: try XcircuiteDesignEditScope(
                targetMountID: mountID,
                databaseID: databaseID,
                baseRevision: baseRevision,
                dependencyRootDigest: dependencyDigest,
                semanticGraphDigest: graphDigest,
                resolutionEvidenceDigest: try digest("4"),
                operationID: operationID,
                budget: XcircuiteDesignEditBudget(
                    maximumPayloadByteCount: 1_048_576,
                    maximumPrimitiveMutationCount: 64,
                    maximumValidationWorkUnitCount: 64
                )
            ),
            operationKey: operationKey,
            handlerVersion: registration.registration.handlerVersion,
            inputSchemaID: registration.inputSchemaID,
            parameterHints: [:],
            verificationRequirements: registration.requiredVerification
        )
        let candidateArtifact = try await XcircuiteCandidatePlanArtifactStore(
            workspaceStore: store,
            operationRegistry: registry
        ).persist(candidatePlan)

        let runtimeConfig = root.appending(path: "runtime.json")
        try encoder.encode(runtimeSpec).write(
            to: runtimeConfig,
            options: .atomic
        )
        let handle = try DatabaseCandidateCLIHandle(
            databaseID: databaseID,
            subjectScopeID: subjectScopeID,
            baseRevision: baseRevision,
            candidateRevision: candidateRevision,
            schemaDigest: schemaDigest,
            dependencyDigest: dependencyDigest,
            graphDigest: graphDigest
        )
        let session = XcircuiteWorkspaceSession(
            mountResolutions: [
                .mounted(XcircuiteResolvedDatabaseMount(
                    mountID: mountID,
                    alias: mount.alias,
                    databaseID: databaseID,
                    exactMainRevision: baseRevision
                )),
            ],
            mounts: [mount],
            providerOrder: [],
            providers: [:],
            handles: [mountID: handle],
            artifactBindings: [],
            artifactAccessor: nil,
            retentionVerifier: nil,
            interfaceVerifier: nil
        )
        let host = DatabaseCandidateCLIHost(
            expectedRoot: root,
            expectedMountID: mountID,
            session: session
        )

        let outputText = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "execute-candidate-plan",
                "--project-root",
                root.path(percentEncoded: false),
                "--run-id",
                runID,
                "--candidate-plan-artifact-id",
                candidateArtifact.logicalID,
                "--runtime-config",
                runtimeConfig.path(percentEncoded: false),
                "--actor",
                "database-candidate-cli-test",
            ],
            context: XcircuiteFlowCLIExecutionContext(databaseHost: host)
        )
        let outputData = try #require(outputText.data(using: .utf8))
        let output = try JSONDecoder().decode(
            XcircuiteFlowCLICandidateExecutionOutput.self,
            from: outputData
        )

        guard case .committed(let receipt)
            = output.execution.commitExecution.commitResult else {
            Issue.record("Expected a committed database candidate.")
            return
        }
        #expect(receipt.candidateRevision == candidateRevision)
        #expect(receipt.operation.authorizationSubjectScopeID == subjectScopeID)
        #expect(output.execution.revisionDiff?.fromRevision == baseRevision)
        #expect(output.execution.revisionDiff?.toRevision == candidateRevision)
        #expect(output.actor.identifier == "database-candidate-cli-test")
        #expect(await handle.submissionCount() == 1)
        #expect(await handle.diffCount() == 1)
        #expect(await session.shutdown() == .alreadyClosed)
        #expect(
            try await store.readJSON(
                DesignMutationPlan.self,
                from: output.artifacts.mutationPlan
            ) == output.execution.mutationPlan
        )
        #expect(
            try await store.readJSON(
                XcircuiteCandidateCommitExecution.self,
                from: output.artifacts.commitExecution
            ) == output.execution.commitExecution
        )
        let revisionDiffArtifact = try #require(output.artifacts.revisionDiff)
        #expect(
            try await store.readJSON(
                DesignRevisionDiff.self,
                from: revisionDiffArtifact
            ) == output.execution.revisionDiff
        )
        let actions = try await store.loadRunActions(runID: runID)
        let action = try #require(actions.first {
            $0.actionKind == "planning.execute-database-candidate-plan"
        })
        #expect(action.inputs == [candidateArtifact.reference])
        #expect(action.outputs == [
            output.artifacts.mutationPlan.reference,
            output.artifacts.commitExecution.reference,
            revisionDiffArtifact.reference,
        ])
    }

    private func makeMount(
        mountID: XcircuiteDatabaseMountID,
        databaseID: DesignDatabaseID,
        requestedAuthorization: [DesignDatabaseAuthorizationGrant] = [
            .read,
            .proposeCandidate,
            .inspectOwnOperationOutcome,
        ]
    ) throws -> XcircuiteDesignDatabaseMount {
        try XcircuiteDesignDatabaseMount(
            mountID: mountID,
            alias: XcircuiteDatabaseMountAlias(rawValue: "active-design"),
            providerProfileID: XcircuiteDatabaseProviderProfileID(
                rawValue: "injected-test-provider"
            ),
            availabilityReference: XcircuiteDesignDatabaseAvailabilityReference(
                namespace: "workspace",
                segments: ["tests", "active-design"]
            ),
            expectedDatabaseID: databaseID,
            requestedAuthorization: DesignDatabaseAuthorizationGrantSet(
                requestedAuthorization
            ),
            requiredFeatureCapabilities: [],
            necessity: .required,
            cachePolicy: .providerOnly
        )
    }

    private func digest(_ character: Character) throws -> ContentDigest {
        try ContentDigest(
            algorithm: .sha256,
            hexadecimalValue: String(repeating: character, count: 64)
        )
    }

    private func persistApprovalArtifact(
        _ approval: FlowApprovalRecord,
        commitExecutionArtifact: FlowArtifactBinding,
        verificationArtifact: FlowArtifactBinding,
        designDiffArtifact: FlowArtifactBinding,
        using store: XcircuiteWorkspaceStore
    ) async throws -> FlowArtifactBinding {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let content = try encoder.encode(approval)
        let descriptor = ArtifactDescriptor(
            role: .output,
            kind: .report,
            format: .json
        )
        let reference = try ArtifactReference(
            digest: try SHA256ContentDigester().digest(data: content),
            byteCount: UInt64(content.count),
            descriptor: descriptor
        )
        let logicalID = "approval-\(approval.stageID)"
        let relativePath = try ArtifactRelativePath(segments: [
            ".xcircuite",
            "runs",
            approval.runID,
            "approvals",
            "\(approval.stageID).json",
        ])
        let action = FlowRunActionRecord(
            actionID: "candidate-human-approval-\(reference.digest.hexadecimalValue)",
            runID: approval.runID,
            stageID: approval.stageID,
            actor: FlowRunActor(
                kind: approval.reviewerKind,
                identifier: approval.reviewer
            ),
            actionKind: FlowRunReviewDecisionKind.approval.rawValue,
            status: .succeeded,
            inputs: [
                commitExecutionArtifact.reference,
                verificationArtifact.reference,
                designDiffArtifact.reference,
            ],
            outputs: [reference],
            context: FlowRunActionContext(
                reviewDecision: FlowRunActionContext.ReviewDecision(
                    kind: .approval,
                    decision: approval.verdict.rawValue,
                    targetID: approval.stageID,
                    targetPath: relativePath.stringValue,
                    reason: approval.note
                )
            ),
            createdAt: approval.createdAt
        )
        let ledger = try await store.appendApprovalArtifact(
            content: content,
            logicalID: logicalID,
            relativePath: relativePath,
            descriptor: descriptor,
            producer: ProducerIdentity(
                kind: .tool,
                identifier: "xcircuite-flow-cli-test-review",
                version: "1"
            ),
            approval: approval,
            action: action
        )
        guard let artifact = ledger.artifacts.first(where: {
            $0.logicalID == logicalID && $0.reference == reference
        }) else {
            throw DatabaseCandidateCLITestError.approvalArtifactNotRetained
        }
        return artifact
    }

    private func remove(_ root: URL) {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record(
                "Failed to clean up database candidate CLI fixture: \(error)"
            )
        }
    }
}

private struct DatabaseCandidateCLIHost: XcircuiteFlowCLIDatabaseHosting {
    let expectedRoot: URL
    let expectedMountID: XcircuiteDatabaseMountID
    let session: XcircuiteWorkspaceSession

    func openWorkspace(
        projectRoot: URL,
        manifest: XcircuiteProjectManifest
    ) async throws -> XcircuiteWorkspaceSession {
        guard projectRoot.standardizedFileURL == expectedRoot.standardizedFileURL,
              manifest.databaseMounts.contains(where: {
                  $0.mountID == expectedMountID
              }) else {
            throw DatabaseCandidateCLITestError.hostInputMismatch
        }
        return session
    }
}

private actor DatabaseCLICreator: XcircuiteFlowCLIDatabaseCreating {
    private let expectedRoot: URL
    private let execution: XcircuiteDatabaseCreationExecution
    private var requests: [XcircuiteDatabaseCreationRequest] = []

    init(
        expectedRoot: URL,
        execution: XcircuiteDatabaseCreationExecution
    ) {
        self.expectedRoot = expectedRoot.standardizedFileURL
        self.execution = execution
    }

    func createDatabase(
        projectRoot: URL,
        _ request: XcircuiteDatabaseCreationRequest
    ) async throws -> XcircuiteDatabaseCreationExecution {
        guard projectRoot.standardizedFileURL == expectedRoot else {
            throw DatabaseCandidateCLITestError.hostInputMismatch
        }
        requests.append(request)
        return execution
    }

    func requestCount() -> Int {
        requests.count
    }
}

private actor DatabaseCandidateCLIHandle:
    DesignDatabaseHandle,
    DesignDisjointMergePublishing
{
    nonisolated let databaseID: DesignDatabaseID
    nonisolated let authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID
    nonisolated let featureCapabilities: DesignCapabilitySet
    nonisolated let authorizationGrants: DesignDatabaseAuthorizationGrantSet
    nonisolated let genesisRevision: DesignRevisionReference

    private let baseRevision: DesignRevisionReference
    private let candidateRevision: DesignRevisionReference
    private let schemaDigest: ContentDigest
    private let dependencyDigest: ContentDigest
    private let graphDigest: ContentDigest
    private let queryBehavior: DatabaseCLISnapshotQueryBehavior
    private let retentionBehavior: DatabaseCLIRetentionBehavior
    private var submissions: UInt32 = 0
    private var diffs: UInt32 = 0
    private var mergeRequest: DesignDisjointMergeRequest?
    private var mergePublicationSubmission:
        DesignDisjointMergePublicationSubmission?
    private var mergePublications: UInt32 = 0
    private var mergePublicationStatusChecks: UInt32 = 0
    private var latestMergePublicationStatus:
        DesignDisjointMergePublicationStatus = .notRecorded
    private var retentionSubmissions: UInt32 = 0
    private var retentionStatusChecks: UInt32 = 0
    private var latestRetentionStatus: DesignRevisionRetentionStatus = .notRecorded
    private var retentionClaims: [DesignRevisionRetentionID: DesignRevisionRetentionClaim] = [:]
    private var referenceUpdates: UInt32 = 0
    private var referenceStatusChecks: UInt32 = 0
    private var latestReferenceStatus: DesignReferenceUpdateStatus = .notRecorded

    init(
        databaseID: DesignDatabaseID,
        subjectScopeID: DesignAuthorizationSubjectScopeID,
        baseRevision: DesignRevisionReference,
        candidateRevision: DesignRevisionReference,
        schemaDigest: ContentDigest,
        dependencyDigest: ContentDigest,
        graphDigest: ContentDigest,
        queryBehavior: DatabaseCLISnapshotQueryBehavior = .projectionUnavailable,
        grants: [DesignDatabaseAuthorizationGrant] = [
            .read,
            .proposeCandidate,
            .inspectOwnOperationOutcome,
        ],
        retentionBehavior: DatabaseCLIRetentionBehavior = .applied
    ) throws {
        self.databaseID = databaseID
        authorizationSubjectScopeID = subjectScopeID
        featureCapabilities = try DesignCapabilitySet(
            [] as [DesignCapabilityDescriptor]
        )
        authorizationGrants = DesignDatabaseAuthorizationGrantSet(grants)
        genesisRevision = baseRevision
        self.baseRevision = baseRevision
        self.candidateRevision = candidateRevision
        self.schemaDigest = schemaDigest
        self.dependencyDigest = dependencyDigest
        self.graphDigest = graphDigest
        self.queryBehavior = queryBehavior
        self.retentionBehavior = retentionBehavior
    }

    func resolve(
        _ selector: DesignRevisionSelector
    ) async throws(DesignDatabaseError) -> DesignRevisionReference {
        _ = selector
        return baseRevision
    }

    func openSnapshot(
        at revision: DesignRevisionReference
    ) async throws(DesignDatabaseError) -> any DesignReadSnapshot {
        guard revision == baseRevision else {
            throw .revisionNotFound(revision)
        }
        return try DatabaseCandidateCLISnapshot(
            revision: baseRevision,
            schemaDigest: schemaDigest,
            dependencyDigest: dependencyDigest,
            graphDigest: graphDigest,
            queryBehavior: queryBehavior
        )
    }

    func diff(
        _ request: DesignRevisionDiffRequest
    ) async throws(DesignDatabaseError) -> DesignRevisionDiff {
        guard request.fromRevision == baseRevision,
              request.toRevision == candidateRevision else {
            throw .revisionNotFound(request.toRevision)
        }
        diffs += 1
        return DesignRevisionDiff(
            fromRevision: request.fromRevision,
            toRevision: request.toRevision,
            stateChanged: true,
            schemaChanged: false,
            dependencyRootChanged: true,
            semanticDependencyGraphChanged: false,
            facetChanges: [],
            resourceReport: DesignRevisionDiffResourceReport(
                facetComparisonCount: 0,
                maximumFacetComparisonCount: request.budget
                    .maximumFacetComparisonCount
            )
        )
    }

    func assessDisjointMerge(
        _ request: DesignDisjointMergeRequest
    ) async throws(DesignDatabaseError) -> DesignDisjointMergeAssessment {
        guard request.baseRevision == baseRevision,
              request.leftRevision == candidateRevision,
              request.rightRevision.databaseID == databaseID else {
            throw .invalidMergeRequest(
                reason: "The CLI requested a merge outside the exact fixture scope."
            )
        }
        mergeRequest = request
        return try DesignDisjointMergeAssessor().assess(
            base: mergeStateDescriptor(
                revision: request.baseRevision,
                parents: []
            ),
            left: mergeStateDescriptor(
                revision: request.leftRevision,
                parents: [request.baseRevision]
            ),
            right: mergeStateDescriptor(
                revision: request.rightRevision,
                parents: [request.baseRevision]
            ),
            baseIsAncestorOfLeft: true,
            baseIsAncestorOfRight: true,
            ancestryRevisionReadCount: 3,
            budget: request.budget
        )
    }

    func publishDisjointMerge(
        _ submission: DesignDisjointMergePublicationSubmission
    ) async throws(DesignDatabaseError) -> DesignDisjointMergePublicationResult {
        guard authorizationGrants.contains(.proposeCandidate),
              submission.candidate.baseRevision.databaseID == databaseID,
              submission.candidate.parentRevisions.allSatisfy({
                $0.databaseID == databaseID
              }),
              submission.validatedStateRevision.databaseID == databaseID,
              submission.validatedStateCommit.plan.databaseID == databaseID,
              submission.candidate.parentRevisions.contains(
                submission.validatedStateCommit.plan.baseRevision
              ) else {
            throw .unauthorized(
                grant: .proposeCandidate,
                subjectScopeID: authorizationSubjectScopeID
            )
        }
        let operation = DesignDatabaseOperationReference(
            databaseID: databaseID,
            authorizationSubjectScopeID: authorizationSubjectScopeID,
            operationID: submission.operationID
        )
        if case .published(let existing) = latestMergePublicationStatus {
            guard existing.operation == operation,
                  existing.requestDigest == submission.requestDigest else {
                throw .idempotencyConflict(operation: operation)
            }
            return .published(existing)
        }
        mergePublicationSubmission = submission
        mergePublications += 1
        let publishedRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 608, low: 6)
        )
        let candidateDigest = try DesignDisjointMergePublicationDigest
            .candidate(submission.candidate, using: SHA256ContentDigester())
        let validatedCommitOperation = DesignDatabaseOperationReference(
            databaseID: databaseID,
            authorizationSubjectScopeID: authorizationSubjectScopeID,
            operationID: submission.validatedStateCommit.operationID
        )
        let changeSetDigest = try DesignDisjointMergePublicationDigest
            .changeSet(
                candidate: submission.candidate,
                validatedStateRevision: submission.validatedStateRevision,
                validatedStateCommitOperation: validatedCommitOperation,
                validatedStateCommitRequestDigest:
                    submission.validatedStateCommit.requestDigest,
                validatedStatePlanDigest:
                    submission.validatedStateCommit.plan.planDigest,
                stateDigest: schemaDigest,
                using: SHA256ContentDigester()
            )
        let outcomeDigest = try DesignDisjointMergePublicationDigest
            .publishedOutcome(
                operation: operation,
                requestDigest: submission.requestDigest,
                candidateDigest: candidateDigest,
                candidateRevision: publishedRevision,
                validatedStateRevision: submission.validatedStateRevision,
                validatedStateCommitOperation: validatedCommitOperation,
                validatedStateCommitRequestDigest:
                    submission.validatedStateCommit.requestDigest,
                validatedStatePlanDigest:
                    submission.validatedStateCommit.plan.planDigest,
                stateDigest: schemaDigest,
                changeSetDigest: changeSetDigest,
                using: SHA256ContentDigester()
            )
        let receipt = DesignDisjointMergePublicationReceipt(
            operation: operation,
            requestDigest: submission.requestDigest,
            candidateDigest: candidateDigest,
            baseRevision: submission.candidate.baseRevision,
            parentRevisions: submission.candidate.parentRevisions,
            validatedStateRevision: submission.validatedStateRevision,
            validatedStateCommitOperation: validatedCommitOperation,
            validatedStateCommitRequestDigest:
                submission.validatedStateCommit.requestDigest,
            validatedStatePlanDigest:
                submission.validatedStateCommit.plan.planDigest,
            candidateRevision: publishedRevision,
            stateDigest: schemaDigest,
            changeSetDigest: changeSetDigest,
            designSchemaBundleDigest:
                submission.candidate.designSchemaBundleDigest,
            dependencyRootDigest: submission.candidate.dependencyRootDigest,
            semanticDependencyGraphDigest:
                submission.candidate.semanticDependencyGraphDigest,
            facetRoots: submission.candidate.facetRoots,
            outcomeDigest: outcomeDigest
        )
        latestMergePublicationStatus = .published(receipt)
        return .outcomeUnknown(DesignDisjointMergePublicationUnknown(
            operation: operation,
            requestDigest: submission.requestDigest
        ))
    }

    func disjointMergePublicationStatus(
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) async throws(DesignDatabaseError) -> DesignDisjointMergePublicationStatus {
        guard operation.databaseID == databaseID,
              operation.authorizationSubjectScopeID
                == authorizationSubjectScopeID else {
            throw .unauthorized(
                grant: .inspectOwnOperationOutcome,
                subjectScopeID: authorizationSubjectScopeID
            )
        }
        mergePublicationStatusChecks += 1
        if case .published(let receipt) = latestMergePublicationStatus {
            guard receipt.operation == operation,
                  receipt.requestDigest == requestDigest else {
                throw .idempotencyConflict(operation: operation)
            }
        }
        return latestMergePublicationStatus
    }

    func submit(
        _ submission: DesignCommitSubmission
    ) async throws(DesignDatabaseError) -> DesignCommitResult {
        guard submission.plan.databaseID == databaseID,
              submission.plan.baseRevision == baseRevision,
              submission.plan.designSchemaBundleDigest == schemaDigest,
              submission.plan.dependencyRootDigest == dependencyDigest,
              submission.plan.semanticDependencyGraphDigest == graphDigest else {
            throw .corruption("The CLI submitted a mutation outside the exact scope.")
        }
        submissions += 1
        return .committed(DesignCommitReceipt(
            operation: DesignDatabaseOperationReference(
                databaseID: databaseID,
                authorizationSubjectScopeID: authorizationSubjectScopeID,
                operationID: submission.operationID
            ),
            requestDigest: submission.requestDigest,
            planDigest: submission.plan.planDigest,
            baseRevision: baseRevision,
            candidateRevision: candidateRevision,
            stateDigest: submission.plan.planDigest,
            changeSetDigest: submission.plan.planDigest,
            designSchemaBundleDigest: schemaDigest,
            dependencyRootDigest: dependencyDigest,
            semanticDependencyGraphDigest: graphDigest,
            facetRoots: [],
            outcomeDigest: submission.requestDigest
        ))
    }

    func commitStatus(
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) async throws(DesignDatabaseError) -> DesignCommitStatus {
        _ = operation
        _ = requestDigest
        throw .closed
    }

    func compareAndSetReference(
        _ request: DesignReferenceUpdateRequest
    ) async throws(DesignDatabaseError) -> DesignReferenceUpdateResult {
        guard authorizationGrants.contains(.promoteReference) else {
            throw .unauthorized(
                grant: .promoteReference,
                subjectScopeID: authorizationSubjectScopeID
            )
        }
        guard request.name == .main,
              request.expectedGeneration == 7,
              request.expectedRevision == baseRevision,
              request.desiredRevision == candidateRevision else {
            throw .corruption("The CLI issued a reference CAS outside its authorization.")
        }
        referenceUpdates += 1
        let receipt = DesignReferenceUpdateReceipt(
            operation: DesignDatabaseOperationReference(
                databaseID: databaseID,
                authorizationSubjectScopeID: authorizationSubjectScopeID,
                operationID: request.operationID
            ),
            name: request.name,
            previousRevision: baseRevision,
            currentRevision: candidateRevision,
            generation: 8,
            outcomeDigest: try DesignReferenceUpdateDigest.appliedOutcome(
                operation: DesignDatabaseOperationReference(
                    databaseID: databaseID,
                    authorizationSubjectScopeID: authorizationSubjectScopeID,
                    operationID: request.operationID
                ),
                requestDigest: request.requestDigest,
                name: request.name,
                previousRevision: baseRevision,
                currentRevision: candidateRevision,
                generation: 8,
                using: SHA256ContentDigester()
            )
        )
        latestReferenceStatus = .applied(receipt)
        return .applied(receipt)
    }

    func referenceStatus(
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) async throws(DesignDatabaseError) -> DesignReferenceUpdateStatus {
        guard operation.databaseID == databaseID,
              operation.authorizationSubjectScopeID
                == authorizationSubjectScopeID else {
            throw .unauthorized(
                grant: .inspectOwnOperationOutcome,
                subjectScopeID: authorizationSubjectScopeID
            )
        }
        referenceStatusChecks += 1
        _ = requestDigest
        return latestReferenceStatus
    }

    func retain(
        _ request: DesignRevisionRetentionRequest
    ) async throws(DesignDatabaseError) -> DesignRevisionRetentionSubmission {
        guard authorizationGrants.contains(.retain) else {
            throw .unauthorized(
                grant: .retain,
                subjectScopeID: authorizationSubjectScopeID
            )
        }
        guard request.revision.databaseID == databaseID else {
            throw .crossDatabaseReference(
                expected: databaseID,
                actual: request.revision.databaseID
            )
        }
        retentionSubmissions += 1
        let receipt = try retentionReceipt(
            operationID: request.operationID,
            requestDigest: request.requestDigest,
            claimID: request.claimID,
            revision: request.revision,
            generation: 1,
            state: .active
        )
        retentionClaims[request.claimID] = DesignRevisionRetentionClaim(
            claimID: request.claimID,
            revision: request.revision,
            ownerSubjectScopeID: authorizationSubjectScopeID,
            reason: request.reason,
            evidenceDigest: request.evidenceDigest,
            generation: receipt.generation,
            state: receipt.state
        )
        latestRetentionStatus = .applied(receipt)
        switch retentionBehavior {
        case .applied:
            return .applied(receipt)
        case .unknownThenApplied:
            return .outcomeUnknown(DesignRevisionRetentionUnknown(
                operation: receipt.operation,
                requestDigest: request.requestDigest
            ))
        }
    }

    func releaseRetention(
        _ request: DesignRevisionRetentionReleaseRequest
    ) async throws(DesignDatabaseError) -> DesignRevisionRetentionSubmission {
        guard authorizationGrants.contains(.retain) else {
            throw .unauthorized(
                grant: .retain,
                subjectScopeID: authorizationSubjectScopeID
            )
        }
        guard request.expectedRevision.databaseID == databaseID else {
            throw .crossDatabaseReference(
                expected: databaseID,
                actual: request.expectedRevision.databaseID
            )
        }
        retentionSubmissions += 1
        let receipt = try retentionReceipt(
            operationID: request.operationID,
            requestDigest: request.requestDigest,
            claimID: request.claimID,
            revision: request.expectedRevision,
            generation: request.expectedGeneration + 1,
            state: .released
        )
        if let current = retentionClaims[request.claimID] {
            retentionClaims[request.claimID] = DesignRevisionRetentionClaim(
                claimID: current.claimID,
                revision: request.expectedRevision,
                ownerSubjectScopeID: current.ownerSubjectScopeID,
                reason: current.reason,
                evidenceDigest: current.evidenceDigest,
                generation: receipt.generation,
                state: receipt.state
            )
        }
        latestRetentionStatus = .applied(receipt)
        switch retentionBehavior {
        case .applied:
            return .applied(receipt)
        case .unknownThenApplied:
            return .outcomeUnknown(DesignRevisionRetentionUnknown(
                operation: receipt.operation,
                requestDigest: request.requestDigest
            ))
        }
    }

    func currentRetentionClaim(
        claimID: DesignRevisionRetentionID
    ) async throws(DesignDatabaseError) -> DesignRevisionRetentionClaim? {
        guard authorizationGrants.contains(.read) else {
            throw .unauthorized(grant: .read, subjectScopeID: authorizationSubjectScopeID)
        }
        guard let claim = retentionClaims[claimID],
              claim.ownerSubjectScopeID == authorizationSubjectScopeID else {
            return nil
        }
        return claim
    }

    func retentionStatus(
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) async throws(DesignDatabaseError) -> DesignRevisionRetentionStatus {
        guard operation.databaseID == databaseID,
              operation.authorizationSubjectScopeID
                == authorizationSubjectScopeID else {
            throw .unauthorized(
                grant: .inspectOwnOperationOutcome,
                subjectScopeID: authorizationSubjectScopeID
            )
        }
        retentionStatusChecks += 1
        switch latestRetentionStatus {
        case .applied(let receipt):
            guard receipt.operation == operation else { return .notRecorded }
            let expectedOutcomeDigest = try DesignRevisionRetentionDigest
                .appliedOutcome(
                    operation: receipt.operation,
                    requestDigest: requestDigest,
                    claimID: receipt.claimID,
                    revision: receipt.revision,
                    generation: receipt.generation,
                    reachabilityGeneration: receipt.reachabilityGeneration,
                    state: receipt.state,
                    using: SHA256ContentDigester()
                )
            guard expectedOutcomeDigest == receipt.outcomeDigest else {
                return .notRecorded
            }
            return latestRetentionStatus
        case .rejected, .inProgress, .notRecorded, .outcomeUnknown:
            return latestRetentionStatus
        }
    }

    func close() async -> DesignDatabaseTermination {
        .closed
    }

    func submissionCount() -> UInt32 {
        submissions
    }

    func diffCount() -> UInt32 {
        diffs
    }

    func lastMergeRequest() -> DesignDisjointMergeRequest? {
        mergeRequest
    }

    func mergePublicationCount() -> UInt32 {
        mergePublications
    }

    func mergePublicationStatusCount() -> UInt32 {
        mergePublicationStatusChecks
    }

    func lastMergePublication() -> DesignDisjointMergePublicationSubmission? {
        mergePublicationSubmission
    }

    func retentionSubmissionCount() -> UInt32 {
        retentionSubmissions
    }

    func retentionStatusCheckCount() -> UInt32 {
        retentionStatusChecks
    }

    func referenceUpdateCount() -> UInt32 {
        referenceUpdates
    }

    func referenceStatusCheckCount() -> UInt32 {
        referenceStatusChecks
    }

    private func mergeStateDescriptor(
        revision: DesignRevisionReference,
        parents: [DesignRevisionReference]
    ) throws(DesignDatabaseError) -> DesignRevisionStateDescriptor {
        try DesignRevisionStateDescriptor(
            revision: revision,
            parents: parents,
            stateDigest: schemaDigest,
            designSchemaBundleDigest: schemaDigest,
            dependencyRootDigest: dependencyDigest,
            semanticDependencyGraphDigest: graphDigest,
            facetRoots: [],
            directChangeRootDigest: schemaDigest
        )
    }

    private func retentionReceipt(
        operationID: DesignDatabaseOperationID,
        requestDigest: ContentDigest,
        claimID: DesignRevisionRetentionID,
        revision: DesignRevisionReference,
        generation: UInt64,
        state: DesignRevisionRetentionState
    ) throws(DesignDatabaseError) -> DesignRevisionRetentionReceipt {
        let operation = DesignDatabaseOperationReference(
            databaseID: databaseID,
            authorizationSubjectScopeID: authorizationSubjectScopeID,
            operationID: operationID
        )
        let reachabilityGeneration = generation + 10
        let outcomeDigest = try DesignRevisionRetentionDigest.appliedOutcome(
            operation: operation,
            requestDigest: requestDigest,
            claimID: claimID,
            revision: revision,
            generation: generation,
            reachabilityGeneration: reachabilityGeneration,
            state: state,
            using: SHA256ContentDigester()
        )
        return DesignRevisionRetentionReceipt(
            operation: operation,
            claimID: claimID,
            revision: revision,
            generation: generation,
            reachabilityGeneration: reachabilityGeneration,
            state: state,
            outcomeDigest: outcomeDigest
        )
    }
}

private actor DatabaseCandidateCLISnapshot: DesignReadSnapshot {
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

    private let queryBehavior: DatabaseCLISnapshotQueryBehavior
    private var isClosed = false

    init(
        revision: DesignRevisionReference,
        schemaDigest: ContentDigest,
        dependencyDigest: ContentDigest,
        graphDigest: ContentDigest,
        queryBehavior: DatabaseCLISnapshotQueryBehavior
    ) throws(DesignDatabaseError) {
        self.revision = revision
        stateDigest = schemaDigest
        designSchemaBundle = try DesignSchemaBundle(
            members: [],
            rootDigest: schemaDigest
        )
        designSchemaBundleDigest = schemaDigest
        directDependencyLock = try DesignDependencyLock(entries: [])
        dependencyRootDigest = dependencyDigest
        semanticDependencyGraphDigest = graphDigest
        directChangeRootDigest = schemaDigest
        materializationBindings = try DesignProjectionMaterializationBindingSet([])
        self.queryBehavior = queryBehavior
    }

    func query(
        _ request: DesignQueryRequest
    ) async throws(DesignDatabaseError) -> DesignQueryPage {
        guard !isClosed else { throw .closed }
        switch queryBehavior {
        case .projectionUnavailable:
            throw .projectionUnavailable(request.family)
        case .emptyPage:
            let materialization = try DesignProjectionMaterializationReference(
                semanticDescriptorDigest: semanticDependencyGraphDigest,
                bindingGeneration: 1,
                physicalCodecVersion: DesignProjectionPhysicalCodecVersion(
                    major: 1,
                    minor: 0
                ),
                physicalProfileDigest: dependencyRootDigest,
                rootNodeDigest: directChangeRootDigest
            )
            return try DesignQueryPage(
                revision: revision,
                designSchemaBundleDigest: designSchemaBundleDigest,
                projectionSemanticDigest: semanticDependencyGraphDigest,
                materialization: materialization,
                rows: [],
                continuation: nil,
                completion: .sourceExhausted,
                report: DesignQueryResourceReport()
            )
        }
    }

    func close() async -> DesignSnapshotTermination {
        guard !isClosed else { return .alreadyClosed }
        isClosed = true
        return .closed
    }
}

private enum DatabaseCandidateCLITestError: Error {
    case hostInputMismatch
    case exportBudgetMismatch
    case approvalArtifactNotRetained
}

private enum DatabaseCLISnapshotQueryBehavior: Sendable {
    case projectionUnavailable
    case emptyPage
}

private enum DatabaseCLIRetentionBehavior: Sendable {
    case applied
    case unknownThenApplied
}

private struct DatabaseCLITestExportDocument: Codable, Sendable, Hashable {
    let revision: DesignRevisionReference
    let maximumPageCount: Int
    let pageFetchLimit: Int
}

private struct DatabaseCLITestDesignExporter: XcircuiteDesignExporting {
    static let exporterKey = "test.canonical-json"
    static let documentSchemaID = "test.design-export.v1"

    let returnedRevision: DesignRevisionReference
    let expectedBudget: XcircuiteDesignExportBudget

    var exporterKey: String { Self.exporterKey }
    var documentSchemaID: String { Self.documentSchemaID }

    func export(
        snapshot: any DesignReadSnapshot,
        budget: XcircuiteDesignExportBudget
    ) async throws -> XcircuiteDesignExportProduct {
        guard budget == expectedBudget else {
            throw DatabaseCandidateCLITestError.exportBudgetMismatch
        }
        let document = DatabaseCLITestExportDocument(
            revision: snapshot.revision,
            maximumPageCount: budget.maximumPageCount,
            pageFetchLimit: budget.pageFetchLimit
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return XcircuiteDesignExportProduct(
            exporterKey: exporterKey,
            documentSchemaID: documentSchemaID,
            revision: returnedRevision,
            state: .present,
            content: try encoder.encode(document)
        )
    }
}


extension XcircuiteFlowCLIDatabaseCandidateExecutionTests {
    @Test("physical hook retains the committed candidate with caller evidence", arguments: [false, true])
    func physicalRetentionUsesAppliedCandidate(reconcile: Bool) async throws {
        let fixture = try physicalRetentionFixture(grants: [.retain, .inspectOwnOperationOutcome],
            behavior: reconcile ? .unknownThenApplied : .applied)
        let outcome = await XcircuitePhysicalCandidateRetentionHook().retain(commit: fixture.commit,
            intent: fixture.intent, retainedPlanArtifact: fixture.plan, using: fixture.handle)
        #expect(outcome.isProtected)
        #expect(outcome.request?.revision == fixture.candidate)
        #expect(outcome.request?.evidenceDigest == fixture.plan.digest)
        #expect(outcome.execution?.reconciliationCheckCount == (reconcile ? 1 : 0))
        #expect(await fixture.handle.retentionSubmissionCount() == 1)
        let decoded = try JSONDecoder().decode(XcircuitePhysicalCandidateRetentionOutcome.self,
            from: JSONEncoder().encode(outcome))
        #expect(decoded == outcome)
        #expect(decoded.isProtected)
    }

    @Test("physical retention requires the authenticated retain grant")
    func physicalRetentionDoesNotInventGrants() async throws {
        let fixture = try physicalRetentionFixture(grants: [.inspectOwnOperationOutcome])
        let outcome = await XcircuitePhysicalCandidateRetentionHook().retain(commit: fixture.commit,
            intent: fixture.intent, retainedPlanArtifact: fixture.plan, using: fixture.handle)
        #expect(outcome.failure == .missingAuthorizationGrant(.retain))
        #expect(!outcome.isProtected)
        #expect(outcome.request?.revision == fixture.candidate)
        #expect(await fixture.handle.retentionSubmissionCount() == 0)
    }

    @Test("physical intent mismatch is rejected before retention submission", arguments: ["mount", "evidence", "subject"])
    func physicalRetentionRejectsAuthorityMismatch(mode: String) async throws {
        let fixture = try physicalRetentionFixture(grants: [.retain, .inspectOwnOperationOutcome],
            differentCommitSubject: mode == "subject")
        let intent = XcircuitePhysicalCandidateRetentionIntent(
            targetMountID: mode == "mount" ? try XcircuiteDatabaseMountID(rawValue: "another") : fixture.intent.targetMountID,
            operationID: fixture.intent.operationID, claimID: fixture.intent.claimID,
            reason: fixture.intent.reason,
            evidenceDigest: mode == "evidence" ? try digest("e") : fixture.intent.evidenceDigest)
        let outcome = await XcircuitePhysicalCandidateRetentionHook().retain(commit: fixture.commit,
            intent: intent, retainedPlanArtifact: fixture.plan, using: fixture.handle)
        #expect(!outcome.isProtected)
        #expect(outcome.failure == (mode == "mount" ? .mountMismatch : mode == "evidence" ? .evidenceMismatch : .commitScopeMismatch))
        #expect(await fixture.handle.retentionSubmissionCount() == 0)
    }

    @Test("unresolved or changed physical retention observations are never protected", arguments: ["in-progress", "unknown", "tampered-request"])
    func physicalRetentionRejectsFalseProtection(mode: String) async throws {
        let fixture = try physicalRetentionFixture(grants: [.retain, .inspectOwnOperationOutcome])
        let valid = await XcircuitePhysicalCandidateRetentionHook().retain(commit: fixture.commit,
            intent: fixture.intent, retainedPlanArtifact: fixture.plan, using: fixture.handle)
        let request = try #require(valid.request)
        let execution = try #require(valid.execution)
        guard case .applied(let receipt) = execution.status else { Issue.record("Missing active receipt"); return }
        let modifiedRequest = DesignRevisionRetentionRequest(operationID: request.operationID,
            claimID: request.claimID, revision: request.revision, reason: request.reason,
            evidenceDigest: request.evidenceDigest,
            requestDigest: mode == "tampered-request" ? try digest("e") : request.requestDigest)
        let status: DesignRevisionRetentionStatus = mode == "in-progress" ? .inProgress
            : mode == "unknown" ? .outcomeUnknown(DesignRevisionRetentionUnknown(
                operation: receipt.operation, requestDigest: request.requestDigest)) : execution.status
        let observation = XcircuitePhysicalCandidateRetentionOutcome(intent: valid.intent,
            candidateRevision: valid.candidateRevision, request: modifiedRequest,
            execution: XcircuiteRevisionRetentionExecution(operationKind: .retain,
                initialSubmission: execution.initialSubmission, status: status, reconciliationCheckCount: 0))
        #expect(!observation.isProtected)
        let decoded = try JSONDecoder().decode(XcircuitePhysicalCandidateRetentionOutcome.self,
            from: JSONEncoder().encode(observation))
        #expect(!decoded.isProtected)
    }

    @Test("failed physical retention preserves raw intent, mutation evidence and failed ledger action")
    func physicalRetentionFailureIsRetained() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "physical-retention-" + UUID().uuidString)
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "physical-retention"
        _ = try await prepareTestRun(runID: runID, store: store)
        let planBytes = Data("retained-candidate-plan".utf8)
        let plan = try await store.persistArtifact(content: planBytes, logicalID: "plan",
            relativePath: ArtifactRelativePath(segments: [".xcircuite", "runs", runID, "database-candidates", "fixture-plan.json"]),
            descriptor: ArtifactDescriptor(role: .output, kind: .report, format: .json), runID: runID, producer: nil, mode: .immutable)
        let fixture = try physicalRetentionFixture(grants: [.inspectOwnOperationOutcome], plan: plan.reference)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let commit = try await store.persistArtifact(content: encoder.encode(fixture.commit), logicalID: "commit",
            relativePath: ArtifactRelativePath(segments: [".xcircuite", "runs", runID, "database-candidates", "fixture-commit.json"]),
            descriptor: ArtifactDescriptor(role: .output, kind: .report, format: .json), runID: runID, producer: nil, mode: .immutable)
        let observation = await XcircuitePhysicalCandidateRetentionHook().retain(commit: fixture.commit,
            intent: fixture.intent, retainedPlanArtifact: plan.reference, using: fixture.handle)
        let raw = try encoder.encode(fixture.intent)
        let actor = FlowRunActor(kind: .cli, identifier: "physical-test")
        let persistence = XcircuitePhysicalCandidateRetentionStore(workspaceStore: store)
        let retained = try await persistence.persist(observation, rawIntent: raw, runID: runID,
            candidatePlanArtifact: plan, commitExecutionArtifact: commit, actor: actor)
        let retry = try await persistence.persist(observation, rawIntent: raw, runID: runID,
            candidatePlanArtifact: plan, commitExecutionArtifact: commit, actor: actor)
        #expect(retry == retained)
        #expect(try await store.loadArtifactContent(for: retained.intent) == raw)
        #expect(try await store.loadArtifactContent(for: plan) == planBytes)
        let decoded = try await store.readJSON(XcircuitePhysicalCandidateRetentionOutcome.self, from: retained.outcome)
        #expect(decoded.failure == .missingAuthorizationGrant(.retain))
        #expect(!decoded.isProtected)
        let actions = try await store.loadRunActions(runID: runID).filter { $0.actionKind == "planning.retain-physical-candidate" }
        #expect(actions.count == 1)
        #expect(actions.first?.status == .failed)
        #expect(actions.first?.inputs == [plan.reference, commit.reference, retained.intent.reference])
    }

    private func physicalRetentionFixture(grants: [DesignDatabaseAuthorizationGrant],
        behavior: DatabaseCLIRetentionBehavior = .applied, differentCommitSubject: Bool = false,
        plan suppliedPlan: ArtifactReference? = nil) throws
        -> (commit: XcircuiteCandidateCommitExecution, intent: XcircuitePhysicalCandidateRetentionIntent,
            plan: ArtifactReference, candidate: DesignRevisionReference, handle: DatabaseCandidateCLIHandle) {
        let database = try DesignDatabaseID(high: 744, low: 1)
        let subject = try DesignAuthorizationSubjectScopeID(high: 744, low: 2)
        let base = DesignRevisionReference(databaseID: database, revisionID: DesignRevisionID(high: 744, low: 3))
        let candidate = DesignRevisionReference(databaseID: database, revisionID: DesignRevisionID(high: 744, low: 4))
        let mount = try XcircuiteDatabaseMountID(rawValue: "physical")
        let operationID = try DesignDatabaseOperationID(rawValue: "physical-import")
        let hash = try digest("a")
        let plan = try suppliedPlan ?? fixtureArtifactBinding(artifactID: "physical-plan", path: "plan.json",
            kind: .report, format: .json, sha256: hash.hexadecimalValue, byteCount: 1, role: .output).reference
        let scope = try XcircuiteDesignEditScope(targetMountID: mount, databaseID: database, baseRevision: base,
            dependencyRootDigest: hash, semanticGraphDigest: hash, resolutionEvidenceDigest: hash,
            operationID: operationID, budget: XcircuiteDesignEditBudget(maximumPayloadByteCount: 4096,
                maximumPrimitiveMutationCount: 8, maximumValidationWorkUnitCount: 64))
        let receipt = DesignCommitReceipt(operation: DesignDatabaseOperationReference(databaseID: database,
            authorizationSubjectScopeID: differentCommitSubject ? try DesignAuthorizationSubjectScopeID(high: 744, low: 9) : subject,
            operationID: operationID), requestDigest: hash, planDigest: hash, baseRevision: base,
            candidateRevision: candidate, stateDigest: hash, changeSetDigest: hash,
            designSchemaBundleDigest: hash, dependencyRootDigest: hash, semanticDependencyGraphDigest: hash,
            facetRoots: [], outcomeDigest: hash)
        let commit = XcircuiteCandidateCommitExecution(runID: "physical-retention", candidatePlanID: "physical-plan",
            operationKey: .init(domainID: "design-database-stage-import", operationID: "physical.floorplan"),
            handlerVersion: "test", editScope: scope, mutationPlanDigest: hash, requestDigest: hash,
            commitResult: .committed(receipt), verificationRequirements: [], reconciliationCheckCount: 0)
        let intent = XcircuitePhysicalCandidateRetentionIntent(targetMountID: mount,
            operationID: try DesignDatabaseOperationID(rawValue: "retain-physical"),
            claimID: try DesignRevisionRetentionID(rawValue: "physical-candidate"),
            reason: try DesignRevisionRetentionReason(rawValue: "physical-repair-review"), evidenceDigest: plan.digest)
        let handle = try DatabaseCandidateCLIHandle(databaseID: database, subjectScopeID: subject,
            baseRevision: base, candidateRevision: candidate, schemaDigest: hash,
            dependencyDigest: hash, graphDigest: hash, grants: grants, retentionBehavior: behavior)
        return (commit, intent, plan, candidate, handle)
    }
}
