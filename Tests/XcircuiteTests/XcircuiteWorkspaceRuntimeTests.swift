import CircuiteFoundation
import CircuiteFoundationCrypto
import CircuiteFoundationFileSystem
import Database
import DesignDatabaseCore
import DesignDatabaseRuntime
import DesignFlowKernel
import Foundation
import Testing
import XcircuiteDatabaseProviders
@testable import Xcircuite

@Suite("Xcircuite workspace runtime", .serialized)
struct XcircuiteWorkspaceRuntimeTests {
    @Test("Workspace cleanup diagnostics retain provider identity and reason")
    func workspaceCleanupDiagnosticsRetainExactFailure() throws {
        let profileID = try XcircuiteDatabaseProviderProfileID(
            rawValue: "local-sqlite"
        )
        let failure = XcircuiteWorkspaceProviderCleanupFailure(
            providerProfileID: profileID,
            reason: "container shutdown rejected an active child lease"
        )
        let encoded = try JSONEncoder().encode(failure)
        #expect(
            try JSONDecoder().decode(
                XcircuiteWorkspaceProviderCleanupFailure.self,
                from: encoded
            ) == failure
        )
        #expect(
            failure.diagnosticDescription
                == "local-sqlite: container shutdown rejected an active child lease"
        )

        let error = XcircuiteWorkspaceRuntimeError.requiredMountFailed(
            mountID: try XcircuiteDatabaseMountID(rawValue: "active-design"),
            failure: .providerProfileUnavailable(profileID),
            cleanupFailures: [failure]
        )
        #expect(error.localizedDescription.contains(failure.reason))
        #expect(
            XcircuiteWorkspaceTermination.cleanupFailed([failure])
                == .cleanupFailed([failure])
        )
    }

    @Test("Managed-local locator maps to one deterministic SQLite path")
    func managedLocalPathIsDeterministic() throws {
        let root = URL(fileURLWithPath: "/tmp/xcircuite-managed-local", isDirectory: true)
        let provider = try XcircuiteManagedLocalSQLiteContainerProvider(
            rootDirectory: root
        )
        let locator = try DesignDatabaseLocator(
            namespace: "workspace",
            segments: ["designs", "active"]
        )

        #expect(
            try provider.databaseURL(for: locator).path(percentEncoded: false)
                == "/tmp/xcircuite-managed-local/workspace/designs/active.sqlite"
        )
    }

    @Test("Workspace creation replays one exact managed-local database")
    func workspaceCreatesAndReplaysExactDatabase() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "xcircuite-workspace-create-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer {
            do {
                try FileManager.default.removeItem(at: root)
            } catch {
                Issue.record(
                    "Failed to remove workspace-creation fixture: \(error)"
                )
            }
        }

        let profileID = try XcircuiteDatabaseProviderProfileID(
            rawValue: "local-sqlite"
        )
        let containerProvider = try XcircuiteManagedLocalSQLiteContainerProvider(
            rootDirectory: root
        )
        let registry = try XcircuiteDatabaseProviderRegistry([
            XcircuiteDatabaseProviderBinding(
                profileID: profileID,
                containerProvider: containerProvider
            ),
        ])
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: 9,
            low: 1
        )
        let runtime = try XcircuiteWorkspaceRuntime(
            providerRegistry: registry,
            authorizationSubjectScopeID: subjectScopeID,
            authorizer: WorkspaceRuntimeTestAuthorizer()
        )
        let databaseID = try DesignDatabaseID(high: 9, low: 2)
        let genesisRevisionID = DesignRevisionID(high: 9, low: 3)
        let mount = try mount(
            id: "created",
            alias: "created-design",
            profileID: profileID,
            databaseID: databaseID,
            necessity: .required,
            requestedAuthorization: DesignDatabaseAuthorizationGrantSet([
                .read,
            ]),
            locatorLeaf: "created"
        )
        let request = try XcircuiteDatabaseCreationRequest(
            mount: mount,
            genesisRevisionID: genesisRevisionID,
            operationID: DesignDatabaseOperationID(
                rawValue: "create-managed-local"
            ),
            declaredFeatureCapabilities: DesignCapabilitySet([])
        )

        let first = try await runtime.createDatabase(request)
        let replay = try await runtime.createDatabase(request)
        guard case .created(let firstCreated) = first,
              case .created(let replayedCreated) = replay else {
            Issue.record("Database creation did not return a reconciled result.")
            return
        }
        #expect(firstCreated.databaseID == databaseID)
        #expect(firstCreated.genesisRevision.revisionID == genesisRevisionID)
        #expect(firstCreated.exactMainRevision == firstCreated.genesisRevision)
        #expect(replayedCreated == firstCreated)

        let manifest = XcircuiteProjectManifest(
            identity: FlowProjectIdentity(
                projectID: "workspace-create-runtime-test",
                displayName: "Workspace Create Runtime Test",
                topDesignName: "TOP"
            ),
            databaseMounts: [mount]
        )
        let session = try await runtime.open(manifest: manifest)
        let handle = try await session.handle(for: mount.mountID)
        #expect(
            try await handle.resolve(.named(.main))
                == firstCreated.exactMainRevision
        )
        #expect(await session.shutdown() == .closed)
    }

    @Test("Workspace opens required mounts, records optional failures, and owns shutdown")
    func workspaceOwnsMountedHandleLifetime() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "xcircuite-workspace-runtime-\(UUID().uuidString)",
            isDirectory: true
        )
        defer {
            do {
                try FileManager.default.removeItem(at: root)
            } catch {
                Issue.record("Failed to remove workspace-runtime fixture: \(error)")
            }
        }

        let containerProvider = try XcircuiteManagedLocalSQLiteContainerProvider(
            rootDirectory: root
        )
        let registration = try XcircuiteDesignDatabaseRegistrationBuilder().build()
        let expectedSchemaIDs: Set<String> = [
            "lsi.circuit-design", "lsi.dft", "lsi.interoperability.opendb", "lsi.layout",
            "lsi.logic-design", "lsi.parasitic", "lsi.pdk-design", "lsi.pdk-profile",
            "lsi.physical", "lsi.standard-cell-library", "lsi.timing",
        ]
        let schemaIDs = registration.designSchemaBundle.members.map(\.schemaID.rawValue)
        #expect(Set(schemaIDs) == expectedSchemaIDs && schemaIDs.count == expectedSchemaIDs.count)
        let adapterIDs = registration.mutationAdapters.keys.map(\.rawValue)
        #expect(Set(adapterIDs) == expectedSchemaIDs)
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(high: 1, low: 1)
        let authorizer = WorkspaceRuntimeTestAuthorizer()
        let locator = try DesignDatabaseLocator(
            namespace: "workspace",
            segments: ["designs", "active"]
        )
        let databaseID = try DesignDatabaseID(high: 1, low: 2)
        let genesisRevisionID = DesignRevisionID(high: 1, low: 3)
        let operationID = try DesignDatabaseOperationID(rawValue: "create-active")
        let capabilities = try DesignCapabilitySet(
            [] as [DesignCapabilityDescriptor]
        )
        let genesisRequest = try DesignDatabaseRuntimeGenesisRequest(
            locator: locator,
            databaseID: databaseID,
            genesisRevisionID: genesisRevisionID,
            authorizationSubjectScopeID: subjectScopeID,
            operationID: operationID,
            declaredFeatureCapabilities: capabilities,
            initialSchemaBundle: registration.designSchemaBundle,
            registrationDigest: registration.registrationDigest
        )
        let seedingProvider = DesignDatabaseRuntimeProvider(
            registration: registration,
            containerProvider: containerProvider,
            authorizationSubjectScopeID: subjectScopeID,
            creationRequestedAuthorization: DesignDatabaseAuthorizationGrantSet([.read]),
            authorizer: authorizer
        )
        let seedHandle = try await seedingProvider.create(
            DesignDatabaseCreateRequest(
                locator: locator,
                databaseID: databaseID,
                genesisRevisionID: genesisRevisionID,
                operationID: operationID,
                initialSchemaBundle: registration.designSchemaBundle,
                declaredFeatureCapabilities: capabilities,
                requestDigest: genesisRequest.requestDigest
            )
        )
        #expect(await seedHandle.close() == .closed)
        #expect(await seedingProvider.close() == .closed)

        let localProfileID = try XcircuiteDatabaseProviderProfileID(
            rawValue: "local-sqlite"
        )
        let missingProfileID = try XcircuiteDatabaseProviderProfileID(
            rawValue: "missing-profile"
        )
        let registry = try XcircuiteDatabaseProviderRegistry([
            XcircuiteDatabaseProviderBinding(
                profileID: localProfileID,
                containerProvider: containerProvider
            ),
        ])
        let runtime = try XcircuiteWorkspaceRuntime(
            providerRegistry: registry,
            authorizationSubjectScopeID: subjectScopeID,
            authorizer: authorizer
        )
        let optionalMount = try mount(
            id: "optional-library",
            alias: "library",
            profileID: missingProfileID,
            databaseID: try DesignDatabaseID(high: 1, low: 4),
            necessity: .optional
        )
        let targetMount = try mount(
            id: "target",
            alias: "active-design",
            profileID: localProfileID,
            databaseID: databaseID,
            necessity: .required,
            requestedAuthorization: DesignDatabaseAuthorizationGrantSet([
                .read,
                .proposeCandidate,
                .inspectOwnOperationOutcome,
            ])
        )
        let manifest = XcircuiteProjectManifest(
            identity: FlowProjectIdentity(
                projectID: "workspace-runtime-test",
                displayName: "Workspace Runtime Test",
                topDesignName: "TOP"
            ),
            databaseMounts: [optionalMount, targetMount]
        )

        let session = try await runtime.open(manifest: manifest)
        #expect(session.mountResolutions.count == 2)
        guard case .unavailable(let unavailableID, .providerProfileUnavailable(let profileID))
            = session.mountResolutions[0] else {
            Issue.record("The optional unavailable mount was not preserved as typed evidence.")
            return
        }
        #expect(unavailableID == optionalMount.mountID)
        #expect(profileID == missingProfileID)
        guard case .mounted(let resolvedTarget) = session.mountResolutions[1] else {
            Issue.record("The required target mount was not opened.")
            return
        }
        #expect(resolvedTarget.databaseID == databaseID)
        #expect(resolvedTarget.exactMainRevision.revisionID == genesisRevisionID)

        let mountedHandle = try await session.handle(for: targetMount.mountID)
        #expect(try await mountedHandle.resolve(.named(.main)) == resolvedTarget.exactMainRevision)

        let editContext = try await session.resolveEditContext(
            targetMountID: targetMount.mountID,
            baseRevision: resolvedTarget.exactMainRevision,
            operationID: DesignDatabaseOperationID(rawValue: "candidate-edit-1"),
            editBudget: XcircuiteDesignEditBudget(
                maximumPayloadByteCount: 1_048_576,
                maximumPrimitiveMutationCount: 1_024,
                maximumValidationWorkUnitCount: 4_096
            ),
            resolutionBudget: XcircuiteDependencyResolutionBudget(),
            resolvedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        #expect(editContext.dependencyGraph.rootRevision == resolvedTarget.exactMainRevision)
        #expect(editContext.dependencyGraph.nodes.count == 1)
        #expect(editContext.dependencyGraph.edges.isEmpty)
        #expect(editContext.resolutionEvidence.mounts.count == 2)
        let resolutionEvidenceData = try editContext.resolutionEvidence.canonicalData()
        let resolutionEvidenceDigest = try SHA256ContentDigester().digest(
            data: resolutionEvidenceData
        )
        #expect(
            editContext.editScope.resolutionEvidenceDigest
                == resolutionEvidenceDigest
        )
        let graphData = try editContext.dependencyGraph.canonicalData()
        let graphText = try #require(String(data: graphData, encoding: .utf8))
        #expect(!graphText.contains(localProfileID.rawValue))
        #expect(!graphText.contains("workspace/designs/active"))

        let projectRoot = root.appending(path: "project", directoryHint: .isDirectory)
        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        let runID = "workspace-resolution-test"
        try await prepareTestRun(runID: runID, store: workspaceStore)
        let dependencyArtifacts = try await XcircuiteWorkspaceDependencyArtifactStore(
            workspaceStore: workspaceStore
        ).persist(editContext, runID: runID)
        let persistedGraphData = try await workspaceStore.loadArtifactContent(
            for: dependencyArtifacts.graph
        )
        let persistedEvidenceData = try await workspaceStore.loadArtifactContent(
            for: dependencyArtifacts.resolutionEvidence
        )
        #expect(persistedGraphData == graphData)
        #expect(persistedEvidenceData == resolutionEvidenceData)

        async let firstShutdown = session.shutdown()
        async let concurrentShutdown = session.shutdown()
        let shutdownResults = await (firstShutdown, concurrentShutdown)
        #expect(shutdownResults.0 == .closed)
        #expect(shutdownResults.1 == .closed)
        await #expect(throws: DesignDatabaseError.self) {
            _ = try await mountedHandle.resolve(.named(.main))
        }
        #expect(await session.shutdown() == .alreadyClosed)
    }

    @Test("Workspace resolves a non-empty exact dependency lock across mounts")
    func workspaceResolvesExactDatabaseDependencies() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "xcircuite-exact-dependency-\(UUID().uuidString)",
            isDirectory: true
        )
        defer {
            do {
                try FileManager.default.removeItem(at: root)
            } catch {
                Issue.record("Failed to remove exact-dependency fixture: \(error)")
            }
        }

        let containerProvider = try XcircuiteManagedLocalSQLiteContainerProvider(
            rootDirectory: root
        )
        let artifactDirectory = root.appendingPathComponent(
            "dependency-artifacts",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: artifactDirectory,
            withIntermediateDirectories: true
        )
        let artifactBytes = Data("exact-model-content".utf8)
        let artifactPath = artifactDirectory.appendingPathComponent("model.bin")
        try artifactBytes.write(to: artifactPath, options: .withoutOverwriting)
        let artifactID = try ArtifactID(
            digest: SHA256ContentDigester().digest(data: artifactBytes),
            byteCount: UInt64(artifactBytes.count)
        )
        let artifactRootID = try ArtifactRootID(rawValue: "dependency-artifacts")
        let artifactReference = ArtifactReference(
            id: artifactID,
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .model,
                format: .raw
            )
        )
        let artifactBinding = try FlowArtifactBinding(
            logicalID: "exact-model",
            reference: artifactReference,
            availability: .local(
                artifactID: artifactID,
                rootID: artifactRootID,
                relativePath: ArtifactRelativePath(segments: ["model.bin"])
            )
        )
        let secondArtifactBytes = Data("exact-second-model-content".utf8)
        let secondArtifactPath = artifactDirectory.appendingPathComponent(
            "model-2.bin"
        )
        try secondArtifactBytes.write(
            to: secondArtifactPath,
            options: .withoutOverwriting
        )
        let secondArtifactID = try ArtifactID(
            digest: SHA256ContentDigester().digest(data: secondArtifactBytes),
            byteCount: UInt64(secondArtifactBytes.count)
        )
        let secondArtifactReference = ArtifactReference(
            id: secondArtifactID,
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .model,
                format: .raw
            )
        )
        let secondArtifactBinding = try FlowArtifactBinding(
            logicalID: "exact-model-2",
            reference: secondArtifactReference,
            availability: .local(
                artifactID: secondArtifactID,
                rootID: artifactRootID,
                relativePath: ArtifactRelativePath(segments: ["model-2.bin"])
            )
        )
        let artifactAccessor = try ArtifactRootCapability(
            rootID: artifactRootID,
            directoryURL: artifactDirectory,
            digester: SHA256ContentDigester()
        )
        let registration = try XcircuiteDesignDatabaseRegistrationBuilder().build()
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(high: 10, low: 11)
        let authorizer = WorkspaceRuntimeTestAuthorizer()
        let grants = DesignDatabaseAuthorizationGrantSet([
            .read,
            .proposeCandidate,
            .inspectOwnOperationOutcome,
        ])
        let seedingProvider = DesignDatabaseRuntimeProvider(
            registration: registration,
            containerProvider: containerProvider,
            authorizationSubjectScopeID: subjectScopeID,
            creationRequestedAuthorization: grants,
            authorizer: authorizer
        )
        let capabilities = try DesignCapabilitySet(
            [] as [DesignCapabilityDescriptor]
        )
        let libraryLocator = try DesignDatabaseLocator(
            namespace: "workspace",
            segments: ["designs", "library"]
        )
        let libraryDatabaseID = try DesignDatabaseID(high: 10, low: 12)
        let libraryGenesisID = DesignRevisionID(high: 10, low: 13)
        let libraryHandle = try await createDatabase(
            provider: seedingProvider,
            registration: registration,
            locator: libraryLocator,
            databaseID: libraryDatabaseID,
            genesisRevisionID: libraryGenesisID,
            operation: "create-library",
            capabilities: capabilities,
            subjectScopeID: subjectScopeID
        )
        let libraryRevision = DesignRevisionReference(
            databaseID: libraryDatabaseID,
            revisionID: libraryGenesisID
        )

        let targetLocator = try DesignDatabaseLocator(
            namespace: "workspace",
            segments: ["designs", "target"]
        )
        let targetDatabaseID = try DesignDatabaseID(high: 10, low: 14)
        let targetGenesisID = DesignRevisionID(high: 10, low: 15)
        let targetHandle = try await createDatabase(
            provider: seedingProvider,
            registration: registration,
            locator: targetLocator,
            databaseID: targetDatabaseID,
            genesisRevisionID: targetGenesisID,
            operation: "create-target",
            capabilities: capabilities,
            subjectScopeID: subjectScopeID
        )
        let targetGenesis = DesignRevisionReference(
            databaseID: targetDatabaseID,
            revisionID: targetGenesisID
        )
        let targetSnapshot = try await targetHandle.openSnapshot(at: targetGenesis)
        let librarySnapshot = try await libraryHandle.openSnapshot(
            at: libraryRevision
        )
        let dependencyEntry = try DesignDependencyLockEntry(
            dependencyID: DesignDependencyID(rawValue: "standard-library"),
            semanticRole: "standard-cell-library",
            target: .databaseRevision(libraryRevision),
            requiredSchemas: registration.designSchemaBundle.members,
            interfaceDigest: try SHA256ContentDigester().digest(
                data: Data("library-interface-v1".utf8)
            ),
            retentionContractIdentity: "not-required"
        )
        let artifactDependencyEntry = try DesignDependencyLockEntry(
            dependencyID: DesignDependencyID(rawValue: "model"),
            semanticRole: "device-model",
            target: .artifactContent(artifactID),
            interfaceDigest: try SHA256ContentDigester().digest(
                data: Data("model-interface-v1".utf8)
            ),
            retentionContractIdentity: "not-required"
        )
        let secondArtifactDependencyEntry = try DesignDependencyLockEntry(
            dependencyID: DesignDependencyID(rawValue: "model-2"),
            semanticRole: "device-model",
            target: .artifactContent(secondArtifactID),
            interfaceDigest: try SHA256ContentDigester().digest(
                data: Data("model-interface-v2".utf8)
            ),
            retentionContractIdentity: "not-required"
        )
        let dependencyLock = try DesignDependencyLock(entries: [
            dependencyEntry,
            artifactDependencyEntry,
            secondArtifactDependencyEntry,
        ])
        let dependencyRoot = try DesignDependencyLockDigest.root(
            dependencyLock,
            using: SHA256ContentDigester()
        )
        let semanticGraphDigest = try DesignSemanticDependencyGraphDigest.root(
            DesignSemanticDependencyGraphIdentity(
                nodes: [
                    try DesignSemanticDependencyGraphIdentity.Node(
                        target: .databaseRevision(libraryRevision),
                        stateDigest: librarySnapshot.stateDigest,
                        designSchemaBundleDigest: librarySnapshot
                            .designSchemaBundleDigest
                    ),
                    try DesignSemanticDependencyGraphIdentity.Node(
                        target: .artifactContent(artifactID)
                    ),
                    try DesignSemanticDependencyGraphIdentity.Node(
                        target: .artifactContent(secondArtifactID)
                    ),
                ],
                edges: [
                    DesignSemanticDependencyGraphIdentity.Edge(
                        source: .root,
                        dependency: dependencyEntry
                    ),
                    DesignSemanticDependencyGraphIdentity.Edge(
                        source: .root,
                        dependency: artifactDependencyEntry
                    ),
                    DesignSemanticDependencyGraphIdentity.Edge(
                        source: .root,
                        dependency: secondArtifactDependencyEntry
                    ),
                ]
            ),
            using: SHA256ContentDigester()
        )
        #expect(await librarySnapshot.close() == .closed)
        let update = try DesignDependencyLockUpdate(
            replacement: dependencyLock,
            dependencyRootDigest: dependencyRoot,
            semanticDependencyGraphDigest: semanticGraphDigest
        )
        let budget = try DesignMutationPlanBudget(
            maximumSegmentCount: 1,
            maximumPayloadByteCount: 1,
            maximumPreparedWriteCount: 1,
            maximumValidationReadCount: 1
        )
        let sourceEvidence = try SHA256ContentDigester().digest(
            data: Data("dependency-update-source".utf8)
        )
        let planDigest = try DesignMutationPlanDigest.plan(
            databaseID: targetDatabaseID,
            baseRevision: targetGenesis,
            designSchemaBundleDigest: targetSnapshot.designSchemaBundleDigest,
            dependencyRootDigest: targetSnapshot.dependencyRootDigest,
            semanticDependencyGraphDigest: targetSnapshot
                .semanticDependencyGraphDigest,
            sourceEvidenceDigest: sourceEvidence,
            budget: budget,
            segments: [],
            dependencyLockUpdate: update,
            using: SHA256ContentDigester()
        )
        let plan = DesignMutationPlan(
            databaseID: targetDatabaseID,
            baseRevision: targetGenesis,
            designSchemaBundleDigest: targetSnapshot.designSchemaBundleDigest,
            dependencyRootDigest: targetSnapshot.dependencyRootDigest,
            semanticDependencyGraphDigest: targetSnapshot
                .semanticDependencyGraphDigest,
            sourceEvidenceDigest: sourceEvidence,
            budget: budget,
            segments: [],
            planDigest: planDigest,
            dependencyLockUpdate: update
        )
        #expect(await targetSnapshot.close() == .closed)
        let operationID = try DesignDatabaseOperationID(
            rawValue: "bind-library-candidate"
        )
        let submission = DesignCommitSubmission(
            operationID: operationID,
            plan: plan,
            requestDigest: try DesignMutationPlanDigest.request(
                operationID: operationID,
                planDigest: planDigest,
                using: SHA256ContentDigester()
            )
        )
        let candidateRevision: DesignRevisionReference
        switch try await targetHandle.submit(submission) {
        case .committed(let receipt):
            candidateRevision = receipt.candidateRevision
        case .rejected(let rejection):
            Issue.record("Dependency update was rejected: \(rejection)")
            return
        case .outcomeUnknown:
            Issue.record("Dependency update returned an unknown outcome.")
            return
        }
        #expect(await libraryHandle.close() == .closed)
        #expect(await targetHandle.close() == .closed)
        #expect(await seedingProvider.close() == .closed)

        let profileID = try XcircuiteDatabaseProviderProfileID(
            rawValue: "local-sqlite"
        )
        let registry = try XcircuiteDatabaseProviderRegistry([
            XcircuiteDatabaseProviderBinding(
                profileID: profileID,
                containerProvider: containerProvider
            ),
        ])
        let runtime = try XcircuiteWorkspaceRuntime(
            providerRegistry: registry,
            authorizationSubjectScopeID: subjectScopeID,
            authorizer: authorizer,
            artifactAccessor: artifactAccessor,
            interfaceVerifier: WorkspaceRuntimeTestInterfaceVerifier()
        )
        let libraryMount = try mount(
            id: "library",
            alias: "standard-library",
            profileID: profileID,
            databaseID: libraryDatabaseID,
            necessity: .required,
            requestedAuthorization: DesignDatabaseAuthorizationGrantSet([.read]),
            locatorLeaf: "library"
        )
        let targetMount = try mount(
            id: "target",
            alias: "active-design",
            profileID: profileID,
            databaseID: targetDatabaseID,
            necessity: .required,
            requestedAuthorization: grants,
            locatorLeaf: "target"
        )
        let manifest = XcircuiteProjectManifest(
            identity: FlowProjectIdentity(
                projectID: "exact-dependency-test",
                displayName: "Exact Dependency Test",
                topDesignName: "TOP"
            ),
            databaseMounts: [libraryMount, targetMount],
            files: [artifactBinding, secondArtifactBinding]
        )
        let session = try await runtime.open(manifest: manifest)
        let context = try await session.resolveEditContext(
            targetMountID: targetMount.mountID,
            baseRevision: candidateRevision,
            operationID: DesignDatabaseOperationID(rawValue: "edit-bound-design"),
            editBudget: try testEditBudget(),
            resolutionBudget: XcircuiteDependencyResolutionBudget(),
            resolvedAt: Date(timeIntervalSince1970: 1_700_000_100)
        )
        #expect(context.dependencyGraph.nodes.count == 4)
        #expect(context.dependencyGraph.edges.count == 3)
        let libraryEdge = try #require(context.dependencyGraph.edges.first {
            $0.dependencyID == dependencyEntry.dependencyID
        })
        #expect(libraryEdge.sourceNodeID == context.dependencyGraph.rootNodeID)
        #expect(libraryEdge.semanticRole == dependencyEntry.semanticRole)
        #expect(libraryEdge.interfaceDigest == dependencyEntry.interfaceDigest)
        let libraryNode = try #require(context.dependencyGraph.nodes.first {
            $0.nodeID == libraryEdge.targetNodeID
        })
        guard case .databaseRevision(let exactLibrary, _, _) = libraryNode.target else {
            Issue.record("The library dependency must resolve to its exact database revision")
            return
        }
        #expect(exactLibrary == libraryRevision)
        #expect(context.dependencyGraph.dependencyRootDigest == dependencyRoot)
        #expect(context.dependencyGraph.semanticGraphDigest == semanticGraphDigest)
        #expect(context.resolutionEvidence.artifacts.count == 2)
        #expect(context.resolutionEvidence.interfaces.count == 3)
        #expect(
            context.resolutionEvidence.accounting.artifactByteCount
                == UInt64(artifactBytes.count + secondArtifactBytes.count)
        )
        #expect(
            context.resolutionEvidence.artifacts.first?.reference.id
                == artifactID
        )
        let libraryEvidence = try #require(
            context.resolutionEvidence.mounts.first {
                $0.mountID == libraryMount.mountID
            }
        )
        guard case .mounted(let libraryRevisions, _, _) = libraryEvidence.outcome else {
            Issue.record("Library mount was not recorded as mounted evidence.")
            return
        }
        #expect(libraryRevisions == [libraryRevision])
        let targetEvidence = try #require(
            context.resolutionEvidence.mounts.first {
                $0.mountID == targetMount.mountID
            }
        )
        guard case .mounted(let targetRevisions, _, _) = targetEvidence.outcome else {
            Issue.record("Target mount was not recorded as mounted evidence.")
            return
        }
        #expect(targetRevisions == [candidateRevision])

        await #expect(throws: XcircuiteWorkspaceEditScopeError.self) {
            _ = try await session.resolveEditContext(
                targetMountID: targetMount.mountID,
                baseRevision: candidateRevision,
                operationID: DesignDatabaseOperationID(rawValue: "budget-failure"),
                editBudget: try testEditBudget(),
                resolutionBudget: XcircuiteDependencyResolutionBudget(
                    maximumMountCount: 2,
                    maximumNodeCount: 1,
                    maximumEdgeCount: 1
                )
            )
        }
        let aggregateArtifactByteLimit = UInt64(
            artifactBytes.count + secondArtifactBytes.count - 1
        )
        do {
            _ = try await session.resolveEditContext(
                targetMountID: targetMount.mountID,
                baseRevision: candidateRevision,
                operationID: DesignDatabaseOperationID(
                    rawValue: "aggregate-artifact-budget-failure"
                ),
                editBudget: try testEditBudget(),
                resolutionBudget: try XcircuiteDependencyResolutionBudget(
                    maximumArtifactPageByteCount: UInt64(
                        max(artifactBytes.count, secondArtifactBytes.count)
                    ),
                    maximumArtifactTotalByteCount: aggregateArtifactByteLimit
                )
            )
            Issue.record("An aggregate artifact budget overrun was accepted.")
        } catch XcircuiteWorkspaceEditScopeError.resolutionBudgetExceeded(
            let resource,
            let maximum,
            let actual
        ) {
            #expect(resource == "artifactTotalByteCount")
            #expect(maximum == aggregateArtifactByteLimit)
            #expect(
                actual == UInt64(
                    artifactBytes.count + secondArtifactBytes.count
                )
            )
        } catch {
            Issue.record("Unexpected aggregate artifact budget error: \(error)")
        }
        #expect(await session.shutdown() == .closed)

        let missingManifest = XcircuiteProjectManifest(
            identity: FlowProjectIdentity(
                projectID: "missing-dependency-test",
                displayName: "Missing Dependency Test",
                topDesignName: "TOP"
            ),
            databaseMounts: [targetMount],
            files: [artifactBinding, secondArtifactBinding]
        )
        let missingSession = try await runtime.open(manifest: missingManifest)
        do {
            _ = try await missingSession.resolveEditContext(
                targetMountID: targetMount.mountID,
                baseRevision: candidateRevision,
                operationID: DesignDatabaseOperationID(rawValue: "missing-library"),
                editBudget: try testEditBudget(),
                resolutionBudget: XcircuiteDependencyResolutionBudget()
            )
            Issue.record("A missing dependency mount was accepted.")
        } catch XcircuiteWorkspaceEditScopeError.dependencyMountUnavailable(
            let missingDatabaseID
        ) {
            #expect(missingDatabaseID == libraryDatabaseID)
        } catch {
            Issue.record("Unexpected missing-mount error: \(error)")
        }
        #expect(await missingSession.shutdown() == .closed)
        do {
            try await artifactAccessor.close().wait()
        } catch {
            Issue.record("Artifact accessor cleanup failed: \(error)")
        }
    }

    private func mount(
        id: String,
        alias: String,
        profileID: XcircuiteDatabaseProviderProfileID,
        databaseID: DesignDatabaseID,
        necessity: XcircuiteDatabaseMountNecessity,
        requestedAuthorization: DesignDatabaseAuthorizationGrantSet =
            DesignDatabaseAuthorizationGrantSet([.read]),
        locatorLeaf: String = "active"
    ) throws -> XcircuiteDesignDatabaseMount {
        try XcircuiteDesignDatabaseMount(
            mountID: XcircuiteDatabaseMountID(rawValue: id),
            alias: XcircuiteDatabaseMountAlias(rawValue: alias),
            providerProfileID: profileID,
            availabilityReference: XcircuiteDesignDatabaseAvailabilityReference(
                namespace: "workspace",
                segments: ["designs", locatorLeaf]
            ),
            expectedDatabaseID: databaseID,
            requestedAuthorization: requestedAuthorization,
            requiredFeatureCapabilities: [],
            necessity: necessity,
            cachePolicy: .providerOnly
        )
    }

    private func createDatabase(
        provider: DesignDatabaseRuntimeProvider,
        registration: DesignDatabaseRuntimeRegistrationBundle,
        locator: DesignDatabaseLocator,
        databaseID: DesignDatabaseID,
        genesisRevisionID: DesignRevisionID,
        operation: String,
        capabilities: DesignCapabilitySet,
        subjectScopeID: DesignAuthorizationSubjectScopeID
    ) async throws -> any DesignDatabaseHandle {
        let operationID = try DesignDatabaseOperationID(rawValue: operation)
        let genesisRequest = try DesignDatabaseRuntimeGenesisRequest(
            locator: locator,
            databaseID: databaseID,
            genesisRevisionID: genesisRevisionID,
            authorizationSubjectScopeID: subjectScopeID,
            operationID: operationID,
            declaredFeatureCapabilities: capabilities,
            initialSchemaBundle: registration.designSchemaBundle,
            registrationDigest: registration.registrationDigest
        )
        return try await provider.create(
            DesignDatabaseCreateRequest(
                locator: locator,
                databaseID: databaseID,
                genesisRevisionID: genesisRevisionID,
                operationID: operationID,
                initialSchemaBundle: registration.designSchemaBundle,
                declaredFeatureCapabilities: capabilities,
                requestDigest: genesisRequest.requestDigest
            )
        )
    }

    private func testEditBudget() throws -> XcircuiteDesignEditBudget {
        try XcircuiteDesignEditBudget(
            maximumPayloadByteCount: 1_048_576,
            maximumPrimitiveMutationCount: 1_024,
            maximumValidationWorkUnitCount: 4_096
        )
    }
}

private struct WorkspaceRuntimeTestAuthorizer: DesignDatabaseAuthorizing {
    func authorizeRequestedGrants(
        _ requestedGrants: DesignDatabaseAuthorizationGrantSet,
        for subjectScopeID: DesignAuthorizationSubjectScopeID
    ) async throws(DesignDatabaseError) -> DesignDatabaseAuthorizationGrantSet {
        try requireUnprivilegedContext()
        return requestedGrants
    }

    func authorize(
        _ grant: DesignDatabaseAuthorizationGrant,
        for subjectScopeID: DesignAuthorizationSubjectScopeID
    ) async throws(DesignDatabaseError) {
        try requireUnprivilegedContext()
    }

    private func requireUnprivilegedContext() throws(DesignDatabaseError) {
        guard RequestAuthorization.context.principal?.roles.contains(
            DesignDatabaseRuntimeStorageSecurity.administratorRole
        ) != true else {
            throw .corruption(
                "The workspace public authorizer inherited the internal Runtime storage role."
            )
        }
    }
}

private struct WorkspaceRuntimeTestInterfaceVerifier:
    XcircuiteDependencyInterfaceVerifying
{
    func verify(
        _ request: XcircuiteDependencyInterfaceVerificationRequest
    ) async throws -> XcircuiteDependencyInterfaceVerificationReceipt {
        switch request.resolvedTarget {
        case .databaseSnapshot(let snapshot):
            guard case .databaseRevision(let revision) = request.target,
                  snapshot.revision == revision else {
                throw WorkspaceRuntimeTestInterfaceError.targetMismatch
            }
        case .artifact(let reference, let receipt):
            guard case .artifactContent(let artifactID) = request.target,
                  reference.id == artifactID,
                  receipt.observedArtifactID == artifactID else {
                throw WorkspaceRuntimeTestInterfaceError.targetMismatch
            }
        }
        return XcircuiteDependencyInterfaceVerificationReceipt(
            target: request.target,
            interfaceDigest: request.expectedInterfaceDigest,
            verifierIdentity: "workspace-runtime-test-interface-verifier",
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

private enum WorkspaceRuntimeTestInterfaceError: Error, Sendable {
    case targetMismatch
}
