import CircuiteFoundation
import DesignDatabaseCore
import DesignDatabaseRuntime
import LogicDesignDatabaseRuntimeAdapter

public struct XcircuiteWorkspaceRuntime: Sendable {
    private let registration: DesignDatabaseRuntimeRegistrationBundle
    private let providerRegistry: XcircuiteDatabaseProviderRegistry
    private let authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID
    private let authorizer: any DesignDatabaseAuthorizing
    private let artifactAccessor: (any ArtifactAccessing)?
    private let retentionVerifier: (
        any XcircuiteDependencyRetentionVerifying
    )?
    private let interfaceVerifier: (
        any XcircuiteDependencyInterfaceVerifying
    )?

    public init(
        providerRegistry: XcircuiteDatabaseProviderRegistry,
        authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID,
        authorizer: any DesignDatabaseAuthorizing,
        artifactAccessor: (any ArtifactAccessing)? = nil,
        actualCellLoader: (any LogicActualCellDatabaseLoading)? = nil,
        retentionVerifier: (
            any XcircuiteDependencyRetentionVerifying
        )? = nil,
        interfaceVerifier: (
            any XcircuiteDependencyInterfaceVerifying
        )? = nil
    ) throws(DesignDatabaseRuntimeError) {
        self.registration = try XcircuiteDesignDatabaseRegistrationBuilder()
            .build(actualCellLoader: actualCellLoader)
        self.providerRegistry = providerRegistry
        self.authorizationSubjectScopeID = authorizationSubjectScopeID
        self.authorizer = authorizer
        self.artifactAccessor = artifactAccessor
        self.retentionVerifier = retentionVerifier
        self.interfaceVerifier = interfaceVerifier
    }

    public func open(
        manifest: XcircuiteProjectManifest
    ) async throws(XcircuiteWorkspaceRuntimeError) -> XcircuiteWorkspaceSession {
        var providers: [
            XcircuiteDatabaseProviderProfileID: DesignDatabaseRuntimeProvider
        ] = [:]
        var providerOrder: [XcircuiteDatabaseProviderProfileID] = []
        var handles: [XcircuiteDatabaseMountID: any DesignDatabaseHandle] = [:]
        var resolutions: [XcircuiteWorkspaceMountResolution] = []

        for mount in manifest.databaseMounts {
            let provider: DesignDatabaseRuntimeProvider
            if let existing = providers[mount.providerProfileID] {
                provider = existing
            } else if let containerProvider = providerRegistry.provider(
                for: mount.providerProfileID
            ) {
                provider = DesignDatabaseRuntimeProvider(
                    registration: registration,
                    containerProvider: containerProvider,
                    authorizationSubjectScopeID: authorizationSubjectScopeID,
                    creationRequestedAuthorization: DesignDatabaseAuthorizationGrantSet([]),
                    authorizer: authorizer
                )
                providers[mount.providerProfileID] = provider
                providerOrder.append(mount.providerProfileID)
            } else {
                let failure = XcircuiteWorkspaceMountFailure
                    .providerProfileUnavailable(mount.providerProfileID)
                if mount.necessity == .optional {
                    resolutions.append(.unavailable(
                        mountID: mount.mountID,
                        failure: failure
                    ))
                    continue
                }
                let cleanupFailures = await Self.closeProviders(
                    providers,
                    in: providerOrder
                )
                throw .requiredMountFailed(
                    mountID: mount.mountID,
                    failure: failure,
                    cleanupFailures: cleanupFailures
                )
            }

            let locator: DesignDatabaseLocator
            do {
                locator = try DesignDatabaseLocator(
                    namespace: mount.availabilityReference.namespace,
                    segments: mount.availabilityReference.segments
                )
            } catch {
                let failure = XcircuiteWorkspaceMountFailure
                    .invalidLocator(String(describing: error))
                if mount.necessity == .optional {
                    resolutions.append(.unavailable(
                        mountID: mount.mountID,
                        failure: failure
                    ))
                    continue
                }
                let cleanupFailures = await Self.closeProviders(
                    providers,
                    in: providerOrder
                )
                throw .requiredMountFailed(
                    mountID: mount.mountID,
                    failure: failure,
                    cleanupFailures: cleanupFailures
                )
            }

            let requiredCapabilities: DesignCapabilitySet
            do {
                requiredCapabilities = try DesignCapabilitySet(
                    mount.requiredFeatureCapabilities.map {
                        DesignCapabilityDescriptor(
                            capabilityID: $0.capabilityID,
                            versions: $0.versions
                        )
                    }
                )
            } catch {
                let failure = XcircuiteWorkspaceMountFailure
                    .invalidCapabilityContract(String(describing: error))
                if mount.necessity == .optional {
                    resolutions.append(.unavailable(
                        mountID: mount.mountID,
                        failure: failure
                    ))
                    continue
                }
                let cleanupFailures = await Self.closeProviders(
                    providers,
                    in: providerOrder
                )
                throw .requiredMountFailed(
                    mountID: mount.mountID,
                    failure: failure,
                    cleanupFailures: cleanupFailures
                )
            }

            var openedHandle: (any DesignDatabaseHandle)?
            do {
                let handle = try await provider.open(
                    DesignDatabaseOpenRequest(
                        locator: locator,
                        expectedDatabaseID: mount.expectedDatabaseID,
                        requiredFeatureCapabilities: requiredCapabilities,
                        requestedAuthorization: mount.requestedAuthorization
                    )
                )
                openedHandle = handle
                let exactMainRevision = try await handle.resolve(.named(.main))
                handles[mount.mountID] = handle
                resolutions.append(.mounted(
                    XcircuiteResolvedDatabaseMount(
                        mountID: mount.mountID,
                        alias: mount.alias,
                        databaseID: mount.expectedDatabaseID,
                        exactMainRevision: exactMainRevision
                    )
                ))
            } catch let error {
                if let openedHandle {
                    _ = await openedHandle.close()
                }
                let failure = XcircuiteWorkspaceMountFailure.database(error)
                if mount.necessity == .optional {
                    resolutions.append(.unavailable(
                        mountID: mount.mountID,
                        failure: failure
                    ))
                    continue
                }
                let cleanupFailures = await Self.closeProviders(
                    providers,
                    in: providerOrder
                )
                throw .requiredMountFailed(
                    mountID: mount.mountID,
                    failure: failure,
                    cleanupFailures: cleanupFailures
                )
            }
        }

        return XcircuiteWorkspaceSession(
            mountResolutions: resolutions,
            mounts: manifest.databaseMounts,
            providerOrder: providerOrder,
            providers: providers,
            handles: handles,
            artifactBindings: manifest.files,
            artifactAccessor: artifactAccessor,
            retentionVerifier: retentionVerifier,
            interfaceVerifier: interfaceVerifier
        )
    }

    public func createDatabase(
        _ request: XcircuiteDatabaseCreationRequest
    ) async throws(XcircuiteWorkspaceRuntimeError)
        -> XcircuiteDatabaseCreationExecution {
        guard let containerProvider = providerRegistry.provider(
            for: request.mount.providerProfileID
        ) else {
            throw .databaseCreationProviderUnavailable(
                request.mount.providerProfileID
            )
        }
        let locator: DesignDatabaseLocator
        do {
            locator = try DesignDatabaseLocator(
                namespace: request.mount.availabilityReference.namespace,
                segments: request.mount.availabilityReference.segments
            )
        } catch {
            throw .invalidDatabaseCreation(String(describing: error))
        }
        let genesisRequest: DesignDatabaseRuntimeGenesisRequest
        do {
            genesisRequest = try DesignDatabaseRuntimeGenesisRequest(
                locator: locator,
                databaseID: request.mount.expectedDatabaseID,
                genesisRevisionID: request.genesisRevisionID,
                authorizationSubjectScopeID: authorizationSubjectScopeID,
                operationID: request.operationID,
                declaredFeatureCapabilities: request
                    .declaredFeatureCapabilities,
                initialSchemaBundle: registration.designSchemaBundle,
                registrationDigest: registration.registrationDigest
            )
        } catch {
            throw .invalidDatabaseCreation(String(describing: error))
        }
        if let expected = request.expectedRequestDigest,
           expected != genesisRequest.requestDigest {
            throw .invalidDatabaseCreation(
                "The expected request digest does not match the canonical runtime request."
            )
        }
        let provider = DesignDatabaseRuntimeProvider(
            registration: registration,
            containerProvider: containerProvider,
            authorizationSubjectScopeID: authorizationSubjectScopeID,
            creationRequestedAuthorization: request.mount
                .requestedAuthorization,
            authorizer: authorizer
        )
        do {
            let handle = try await provider.create(
                DesignDatabaseCreateRequest(
                    locator: locator,
                    databaseID: request.mount.expectedDatabaseID,
                    genesisRevisionID: request.genesisRevisionID,
                    operationID: request.operationID,
                    initialSchemaBundle: registration.designSchemaBundle,
                    declaredFeatureCapabilities: request
                        .declaredFeatureCapabilities,
                    requestDigest: genesisRequest.requestDigest
                )
            )
            guard handle.databaseID == request.mount.expectedDatabaseID,
                  handle.genesisRevision.revisionID
                    == request.genesisRevisionID,
                  handle.genesisRevision.databaseID == handle.databaseID else {
                throw DesignDatabaseError.corruption(
                    "The created handle does not match the requested database/genesis identity."
                )
            }
            let exactMainRevision = try await handle.resolve(.named(.main))
            guard exactMainRevision == handle.genesisRevision else {
                throw DesignDatabaseError.corruption(
                    "A newly created database did not bind main to its exact genesis revision."
                )
            }
            let execution = XcircuiteDatabaseCreationExecution.created(
                XcircuiteCreatedDatabase(
                    mountID: request.mount.mountID,
                    databaseID: handle.databaseID,
                    genesisRevision: handle.genesisRevision,
                    exactMainRevision: exactMainRevision,
                    designSchemaBundleDigest: registration
                        .designSchemaBundleDigest,
                    registrationDigest: registration.registrationDigest,
                    requestDigest: genesisRequest.requestDigest,
                    featureCapabilities: handle.featureCapabilities,
                    effectiveAuthorization: handle.authorizationGrants
                )
            )
            try await closeCreationProvider(
                provider,
                mountID: request.mount.mountID,
                operationOutcome: String(describing: execution)
            )
            return execution
        } catch let error as DesignDatabaseError {
            let execution: XcircuiteDatabaseCreationExecution?
            if case .outcomeUnknown(let operation, let requestDigest) = error {
                execution = .outcomeUnknown(
                    XcircuiteDatabaseCreationUnknown(
                        operation: operation,
                        requestDigest: requestDigest
                    )
                )
            } else {
                execution = nil
            }
            try await closeCreationProvider(
                provider,
                mountID: request.mount.mountID,
                operationOutcome: execution.map(String.init(describing:))
                    ?? String(describing: error)
            )
            if let execution { return execution }
            throw .databaseCreationFailed(
                mountID: request.mount.mountID,
                error: error
            )
        } catch let error as XcircuiteWorkspaceRuntimeError {
            throw error
        } catch {
            let failure = String(describing: error)
            if case .cleanupFailed(let reason) = await provider.close() {
                throw .databaseCreationAndCleanupFailed(
                    mountID: request.mount.mountID,
                    creationFailure: failure,
                    cleanupFailure: reason
                )
            }
            throw .invalidDatabaseCreation(failure)
        }
    }

    private func closeCreationProvider(
        _ provider: DesignDatabaseRuntimeProvider,
        mountID: XcircuiteDatabaseMountID,
        operationOutcome: String
    ) async throws(XcircuiteWorkspaceRuntimeError) {
        switch await provider.close() {
        case .closed, .alreadyClosed:
            return
        case .cleanupFailed(let reason):
            throw .databaseCreationAndCleanupFailed(
                mountID: mountID,
                creationFailure: operationOutcome,
                cleanupFailure: reason
            )
        }
    }

    private static func closeProviders(
        _ providers: [
            XcircuiteDatabaseProviderProfileID: DesignDatabaseRuntimeProvider
        ],
        in providerOrder: [XcircuiteDatabaseProviderProfileID]
    ) async -> [XcircuiteWorkspaceProviderCleanupFailure] {
        var failures: [XcircuiteWorkspaceProviderCleanupFailure] = []
        for profileID in providerOrder.reversed() {
            guard let provider = providers[profileID] else { continue }
            if case .cleanupFailed(let reason) = await provider.close() {
                failures.append(
                    XcircuiteWorkspaceProviderCleanupFailure(
                        providerProfileID: profileID,
                        reason: reason
                    )
                )
            }
        }
        return failures.sorted()
    }
}
