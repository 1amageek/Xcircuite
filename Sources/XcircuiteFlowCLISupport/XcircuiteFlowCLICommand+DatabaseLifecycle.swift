import CircuiteFoundation
import DesignDatabaseCore
import Foundation
import Xcircuite

extension XcircuiteFlowCLICommand {
    static func createDatabase(
        arguments: [String],
        context: XcircuiteFlowCLIExecutionContext
    ) async throws -> String {
        let argumentResult = try databaseLifecycleArgumentResult(
            arguments: arguments,
            helpText: createDatabaseHelpText
        )
        let options: DatabaseLifecycleOptions
        switch argumentResult {
        case .help(let helpText):
            return helpText
        case .options(let parsedOptions):
            options = parsedOptions
        }
        guard let databaseCreator = context.databaseCreator else {
            throw XcircuiteFlowCLIError.databaseCreationUnavailable
        }

        do {
            let request = try decodeJSONFile(
                XcircuiteDatabaseCreationRequest.self,
                from: options.requestPath,
                option: "--request"
            )
            let workspaceStore = try XcircuiteWorkspaceStore(
                projectRoot: options.projectRoot
            )
            let manifest = try await workspaceStore.loadManifest()
            try validateCreationMountAdmission(
                request.mount,
                against: manifest
            )
            let execution = try await databaseCreator.createDatabase(
                projectRoot: options.projectRoot,
                request
            )
            switch execution {
            case .created(let created):
                try validateCreatedDatabase(created, for: request)
                do {
                    _ = try await workspaceStore.upsertDatabaseMount(
                        request.mount
                    )
                } catch {
                    throw XcircuiteFlowCLIError
                        .databaseCreationMountPersistenceFailed(
                            mountID: request.mount.mountID.rawValue,
                            databaseID: String(describing: created.databaseID),
                            requestDigest: String(
                                describing: created.requestDigest
                            ),
                            reason: String(describing: error)
                        )
                }
                return try encode(
                    XcircuiteFlowCLIDatabaseCreationOutput(
                        execution: execution,
                        mountPersistence: .persisted
                    ),
                    pretty: options.pretty
                )
            case .outcomeUnknown(let unknown):
                guard unknown.operation.databaseID
                        == request.mount.expectedDatabaseID,
                      unknown.operation.operationID == request.operationID else {
                    throw XcircuiteFlowCLIError.databaseCreationFailed(
                        "The creator returned an unknown outcome for another database operation."
                    )
                }
                if let expectedRequestDigest = request.expectedRequestDigest,
                   unknown.requestDigest != expectedRequestDigest {
                    throw XcircuiteFlowCLIError.databaseCreationFailed(
                        "The creator returned an unknown outcome for another request digest."
                    )
                }
                return try encode(
                    XcircuiteFlowCLIDatabaseCreationOutput(
                        execution: execution,
                        mountPersistence: .notAttemptedOutcomeUnknown
                    ),
                    pretty: options.pretty
                )
            }
        } catch let error as XcircuiteFlowCLIError {
            throw error
        } catch {
            throw XcircuiteFlowCLIError.databaseCreationFailed(
                String(describing: error)
            )
        }
    }

    static func openDatabaseMount(
        arguments: [String],
        context: XcircuiteFlowCLIExecutionContext
    ) async throws -> String {
        let argumentResult = try databaseLifecycleArgumentResult(
            arguments: arguments,
            helpText: openDatabaseMountHelpText
        )
        let options: DatabaseLifecycleOptions
        switch argumentResult {
        case .help(let helpText):
            return helpText
        case .options(let parsedOptions):
            options = parsedOptions
        }
        guard let databaseHost = context.databaseHost else {
            throw XcircuiteFlowCLIError.databaseOpenUnavailable
        }

        do {
            let request = try decodeJSONFile(
                XcircuiteFlowCLIDatabaseOpenRequest.self,
                from: options.requestPath,
                option: "--request"
            )
            let workspaceStore = try XcircuiteWorkspaceStore(
                projectRoot: options.projectRoot
            )
            let manifest = try await workspaceStore.loadManifest()
            guard let targetMount = manifest.databaseMounts.first(where: {
                $0.mountID == request.targetMountID
            }) else {
                throw XcircuiteFlowCLIError.databaseOpenFailed(
                    "The requested mount is not declared by the workspace manifest."
                )
            }
            let session = try await databaseHost.openWorkspace(
                projectRoot: options.projectRoot,
                manifest: manifest
            )
            do {
                let handle = try await session.handle(
                    for: request.targetMountID
                )
                try validateOpenedDatabaseHandle(handle, for: targetMount)
                guard let exactMainRevision = session.mountResolutions
                    .compactMap({ resolution -> DesignRevisionReference? in
                        guard case .mounted(let mounted) = resolution,
                              mounted.mountID == request.targetMountID else {
                            return nil
                        }
                        return mounted.exactMainRevision
                    })
                    .first else {
                    throw XcircuiteFlowCLIError.databaseOpenFailed(
                        "The workspace session did not retain an exact mounted main revision."
                    )
                }
                guard exactMainRevision.databaseID == handle.databaseID else {
                    throw XcircuiteFlowCLIError.databaseOpenFailed(
                        "The mounted main revision belongs to another database."
                    )
                }
                let snapshot = try await handle.openSnapshot(
                    at: exactMainRevision
                )
                do {
                    guard snapshot.revision == exactMainRevision else {
                        throw XcircuiteFlowCLIError.databaseOpenFailed(
                            "The provider opened another revision."
                        )
                    }
                    let descriptor = try DesignRevisionStateDescriptor(
                        revision: snapshot.revision,
                        parents: snapshot.parents,
                        stateDigest: snapshot.stateDigest,
                        designSchemaBundleDigest: snapshot
                            .designSchemaBundleDigest,
                        dependencyRootDigest: snapshot.dependencyRootDigest,
                        semanticDependencyGraphDigest: snapshot
                            .semanticDependencyGraphDigest,
                        facetRoots: snapshot.facetRoots,
                        directChangeRootDigest: snapshot
                            .directChangeRootDigest
                    )
                    let output = XcircuiteFlowCLIDatabaseOpenOutput(
                        targetMountID: request.targetMountID,
                        databaseID: handle.databaseID,
                        authorizationSubjectScopeID: handle
                            .authorizationSubjectScopeID,
                        genesisRevision: handle.genesisRevision,
                        exactMainRevision: exactMainRevision,
                        featureCapabilities: handle.featureCapabilities,
                        effectiveAuthorization: handle.authorizationGrants,
                        snapshot: descriptor,
                        designSchemaBundle: snapshot.designSchemaBundle,
                        directDependencyLock: snapshot.directDependencyLock,
                        projectionSemantics: snapshot.projectionSemantics,
                        materializationBindings: snapshot
                            .materializationBindings
                    )
                    _ = await snapshot.close()
                    try await requireCleanDatabaseOpenSessionShutdown(
                        session
                    )
                    return try encode(output, pretty: options.pretty)
                } catch {
                    _ = await snapshot.close()
                    throw error
                }
            } catch {
                let termination = await session.shutdown()
                if case .cleanupFailed(let providerProfileIDs) = termination {
                    throw XcircuiteFlowCLIError
                        .databaseOpenAndCleanupFailed(
                            open: String(describing: error),
                            providerProfileIDs: providerProfileIDs
                                .map(\.diagnosticDescription)
                                .sorted()
                        )
                }
                throw error
            }
        } catch let error as XcircuiteFlowCLIError {
            throw error
        } catch {
            throw XcircuiteFlowCLIError.databaseOpenFailed(
                String(describing: error)
            )
        }
    }

    private static func databaseLifecycleArgumentResult(
        arguments: [String],
        helpText: String
    ) throws -> DatabaseLifecycleArgumentResult {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var requestPath: URL?
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--request":
                requestPath = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return .help(helpText)
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let requestPath else {
            throw XcircuiteFlowCLIError.missingOption("--request")
        }
        return .options(
            DatabaseLifecycleOptions(
                projectRoot: projectRoot,
                requestPath: requestPath,
                pretty: pretty
            )
        )
    }

    private static func validateCreationMountAdmission(
        _ mount: XcircuiteDesignDatabaseMount,
        against manifest: XcircuiteProjectManifest
    ) throws {
        if let existing = manifest.databaseMounts.first(where: {
            $0.mountID == mount.mountID
        }), existing != mount {
            throw XcircuiteFlowCLIError.databaseCreationFailed(
                "Mount ID '\(mount.mountID.rawValue)' is already bound to another declaration."
            )
        }
        guard !manifest.databaseMounts.contains(where: {
            $0.mountID != mount.mountID && $0.alias == mount.alias
        }) else {
            throw XcircuiteFlowCLIError.databaseCreationFailed(
                "Mount alias '\(mount.alias.rawValue)' is already bound to another mount."
            )
        }
        guard !manifest.databaseMounts.contains(where: {
            $0.mountID != mount.mountID
                && $0.expectedDatabaseID == mount.expectedDatabaseID
        }) else {
            throw XcircuiteFlowCLIError.databaseCreationFailed(
                "The requested database identity is already bound to another mount."
            )
        }
    }

    private static func validateCreatedDatabase(
        _ created: XcircuiteCreatedDatabase,
        for request: XcircuiteDatabaseCreationRequest
    ) throws {
        guard created.mountID == request.mount.mountID,
              created.databaseID == request.mount.expectedDatabaseID,
              created.genesisRevision.databaseID == created.databaseID,
              created.genesisRevision.revisionID
                == request.genesisRevisionID,
              created.exactMainRevision == created.genesisRevision else {
            throw XcircuiteFlowCLIError.databaseCreationFailed(
                "The creator returned another mount, database, genesis, or main identity."
            )
        }
        guard created.effectiveAuthorization.contains(.read) else {
            throw XcircuiteFlowCLIError.databaseCreationFailed(
                "The created database result does not grant the read access required to verify genesis/main."
            )
        }
        guard created.effectiveAuthorization
                == request.mount.requestedAuthorization else {
            throw XcircuiteFlowCLIError.databaseCreationFailed(
                "The created database result does not match the mount's requested authorization."
            )
        }
        if let unmetCapability = firstUnmetRequiredCapability(
            in: created.featureCapabilities,
            for: request.mount
        ) {
            throw XcircuiteFlowCLIError.databaseCreationFailed(
                "The created database result does not satisfy required capability '\(unmetCapability.capabilityID.rawValue)'."
            )
        }
        if let expectedRequestDigest = request.expectedRequestDigest,
           created.requestDigest != expectedRequestDigest {
            throw XcircuiteFlowCLIError.databaseCreationFailed(
                "The creator returned another request digest."
            )
        }
    }

    private static func validateOpenedDatabaseHandle(
        _ handle: any DesignDatabaseHandle,
        for mount: XcircuiteDesignDatabaseMount
    ) throws {
        guard handle.databaseID == mount.expectedDatabaseID else {
            throw XcircuiteFlowCLIError.databaseOpenFailed(
                "The mounted handle belongs to another database."
            )
        }
        guard handle.authorizationGrants == mount.requestedAuthorization else {
            throw XcircuiteFlowCLIError.databaseOpenFailed(
                "The mounted handle authorization does not match the manifest request."
            )
        }
        guard handle.authorizationGrants.contains(.read) else {
            throw XcircuiteFlowCLIError.databaseOpenFailed(
                "The mounted handle does not grant read access."
            )
        }
        if let unmetCapability = firstUnmetRequiredCapability(
            in: handle.featureCapabilities,
            for: mount
        ) {
            throw XcircuiteFlowCLIError.databaseOpenFailed(
                "The mounted handle does not satisfy required capability '\(unmetCapability.capabilityID.rawValue)'."
            )
        }
    }

    private static func firstUnmetRequiredCapability(
        in capabilities: DesignCapabilitySet,
        for mount: XcircuiteDesignDatabaseMount
    ) -> DesignCapabilityRequirement? {
        mount.requiredFeatureCapabilities.first { requirement in
            guard let descriptor = capabilities.descriptors.first(where: {
                $0.capabilityID == requirement.capabilityID
            }) else {
                return true
            }
            return descriptor.versions.intersection(with: requirement.versions)
                == nil
        }
    }

    private static func requireCleanDatabaseOpenSessionShutdown(
        _ session: XcircuiteWorkspaceSession
    ) async throws {
        switch await session.shutdown() {
        case .closed, .alreadyClosed:
            return
        case .cleanupFailed(let providerProfileIDs):
            throw XcircuiteFlowCLIError.databaseWorkspaceCleanupFailed(
                providerProfileIDs.map(\.diagnosticDescription).sorted()
            )
        }
    }
}

private struct DatabaseLifecycleOptions {
    let projectRoot: URL
    let requestPath: URL
    let pretty: Bool
}

private enum DatabaseLifecycleArgumentResult {
    case help(String)
    case options(DatabaseLifecycleOptions)
}
