import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import Xcircuite

extension XcircuiteFlowCLICommand {
    /// Lists the registered operations that a design change can name.
    static func listDesignOperations(arguments: [String]) throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var runtimeConfig: URL?
        var pretty = false
        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--runtime-config":
                runtimeConfig = URL(filePath: try parser.requiredValue(after: argument))
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return listDesignOperationsHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }
        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let runtimeConfig else {
            throw XcircuiteFlowCLIError.missingOption("--runtime-config")
        }
        let registry = try operationRegistry(
            runtimeConfig: runtimeConfig,
            projectRoot: projectRoot,
            store: try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        )
        return try encode(XcircuiteOperationCatalog(registry: registry), pretty: pretty)
    }

    /// Admits one authored design change and retains its exact bytes.
    static func submitDesignChange(arguments: [String]) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var runID: String?
        var changeURL: URL?
        var runtimeConfig: URL?
        var pretty = false
        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--run-id":
                runID = try parser.requiredValue(after: argument)
            case "--change":
                changeURL = URL(filePath: try parser.requiredValue(after: argument))
            case "--runtime-config":
                runtimeConfig = URL(filePath: try parser.requiredValue(after: argument))
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return submitDesignChangeHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }
        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let runID else {
            throw XcircuiteFlowCLIError.missingOption("--run-id")
        }
        guard let changeURL else {
            throw XcircuiteFlowCLIError.missingOption("--change")
        }
        guard let runtimeConfig else {
            throw XcircuiteFlowCLIError.missingOption("--runtime-config")
        }
        let content = try readInputFileData(from: changeURL, option: "--change")
        let store = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        let registry = try operationRegistry(
            runtimeConfig: runtimeConfig,
            projectRoot: projectRoot,
            store: store
        )
        do {
            let admitted = try await XcircuiteDesignChangeArtifactStore(
                workspaceStore: store,
                operationRegistry: registry
            ).admit(content, runID: runID)
            return try encode(admitted.artifact, pretty: pretty)
        } catch let error as XcircuiteDesignChangeArtifactStoreError {
            throw XcircuiteFlowCLIError.designChangeRejected(String(describing: error))
        }
    }

    static func executeDesignChange(
        arguments: [String],
        context: XcircuiteFlowCLIExecutionContext
    ) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var runID: String?
        var importSourceRunID: String?
        var changeArtifactID: String?
        var changePath: String?
        var runtimeConfig: URL?
        var physicalRetentionIntentPath: URL?
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--run-id":
                runID = try parser.requiredValue(after: argument)
            case "--import-source-run-id":
                importSourceRunID = try parser.requiredValue(after: argument)
            case "--change-artifact-id":
                changeArtifactID = try parser.requiredValue(after: argument)
            case "--change-path":
                changePath = try parser.requiredValue(after: argument)
            case "--runtime-config":
                runtimeConfig = URL(filePath: try parser.requiredValue(after: argument))
            case "--physical-retention-intent":
                physicalRetentionIntentPath = URL(filePath: try parser.requiredValue(after: argument))
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return executeDesignChangeHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let runID else {
            throw XcircuiteFlowCLIError.missingOption("--run-id")
        }
        guard let databaseHost = context.databaseHost else {
            throw XcircuiteFlowCLIError.databaseBoundCandidateExecutionUnavailable
        }
        guard let runtimeConfig else {
            throw XcircuiteFlowCLIError.missingOption("--runtime-config")
        }
        guard changeArtifactID != nil || changePath != nil else {
            throw XcircuiteFlowCLIError.missingOption(
                "--change-artifact-id or --change-path"
            )
        }
        do {
            let workspaceStore = try XcircuiteWorkspaceStore(
                projectRoot: projectRoot
            )
            guard let designChangeBinding = try await designChangeBinding(
                artifactID: changeArtifactID,
                path: changePath,
                runID: runID,
                store: workspaceStore
            ) else {
                throw XcircuiteFlowCLIError.invalidValue(
                    option: "--change-artifact-id/--change-path",
                    value: "no exact design change binding"
                )
            }
            let designChange = try await workspaceStore.readJSON(
                XcircuiteDesignChange.self,
                from: designChangeBinding
            )
            guard designChange.runID == runID else {
                throw XcircuiteFlowCLIError.invalidValue(
                    option: "--run-id",
                    value: runID
                )
            }
            let runtimeSpec = try XcircuiteFlowRuntimeSpec.load(
                from: runtimeConfig
            )
            try runtimeSpec.validate(projectRoot: projectRoot)
            let operationRegistry = try runtimeSpec.makeOperationRegistry(
                mutationInputReader: workspaceStore
            )
            // Verifying the retained inputs first keeps a defective change from
            // opening the database.
            try await XcircuiteDesignChangeArtifactStore(
                workspaceStore: workspaceStore,
                operationRegistry: operationRegistry
            ).validate(designChange)
            let targetFacets = operationRegistry.mutationRegistration(for: designChange.operationKey)?.targetFacetIDs
                ?? operationRegistry.stageThenImportRegistration(for: designChange.operationKey)?.targetFacetIDs ?? []
            let isPhysical = targetFacets.contains(where: { $0.rawValue == "physical.implementation" })
            let physicalIntent: XcircuitePhysicalCandidateRetentionIntent?
            let rawPhysicalIntent: Data?
            if isPhysical {
                guard let physicalRetentionIntentPath else {
                    throw XcircuiteFlowCLIError.missingOption("--physical-retention-intent")
                }
                let content = try readPhysicalRetentionIntent(at: physicalRetentionIntentPath,
                    maximumByteCount: designChange.editScope.budget.maximumPayloadByteCount)
                let intent = try JSONDecoder().decode(XcircuitePhysicalCandidateRetentionIntent.self, from: content)
                guard intent.schemaVersion == XcircuitePhysicalCandidateRetentionIntent.currentSchemaVersion,
                      intent.targetMountID == designChange.editScope.targetMountID,
                      intent.evidenceDigest == designChangeBinding.reference.digest else {
                    throw XcircuiteFlowCLIError.invalidValue(option: "--physical-retention-intent",
                        value: "Expected the exact mount and retained design-change digest.")
                }
                physicalIntent = intent; rawPhysicalIntent = content
            } else {
                guard physicalRetentionIntentPath == nil else {
                    throw XcircuiteFlowCLIError.invalidValue(option: "--physical-retention-intent",
                        value: "Retention intent is specific to physical implementation mutations.")
                }
                physicalIntent = nil; rawPhysicalIntent = nil
            }
            let manifest = try await workspaceStore.loadManifest()
            let session = try await databaseHost.openWorkspace(
                projectRoot: projectRoot,
                manifest: manifest
            )
            do {
                let database = try await session.handle(
                    for: designChange.editScope.targetMountID
                )
                let executor = XcircuiteDesignChangeExecutor(
                    operationRegistry: operationRegistry
                )
                let execution: XcircuiteCandidateMutationExecution
                switch operationRegistry.registration(
                    for: designChange.operationKey
                )?.kind {
                case .stageThenImport:
                    guard let importSourceRunID else {
                        throw XcircuiteFlowCLIError.missingOption(
                            "--import-source-run-id"
                        )
                    }
                    let retainedStageResult = try await
                        XcircuiteRetainedImportStageResultResolver(
                            workspaceStore: workspaceStore
                        ).resolve(
                            runID: importSourceRunID,
                            stageID: designChange.operationKey.operationID,
                            maximumReferencedArtifactByteCount: designChange
                                .editScope.budget.maximumPayloadByteCount
                        )
                    execution = try await executor.execute(
                        designChange,
                        importing: retainedStageResult,
                        using: database
                    )
                case .mutation, .stage, .none:
                    execution = try await executor.execute(
                        designChange,
                        using: database
                    )
                }
                let executionActor = FlowRunActor(
                    kind: .cli,
                    identifier: "xcircuite-flow"
                )
                let artifacts = try await XcircuiteCandidateMutationExecutionStore(
                    workspaceStore: workspaceStore
                ).persist(
                    execution,
                    designChangeArtifact: designChangeBinding,
                    actor: executionActor
                )
                if let physicalIntent, let rawPhysicalIntent {
                    let retention = await XcircuitePhysicalCandidateRetentionHook().retain(
                        commit: execution.commitExecution, intent: physicalIntent,
                        retainedPlanArtifact: designChangeBinding.reference, using: database)
                    let retentionArtifacts = try await XcircuitePhysicalCandidateRetentionStore(
                        workspaceStore: workspaceStore).persist(retention, rawIntent: rawPhysicalIntent,
                            runID: runID, designChangeArtifact: designChangeBinding,
                            commitExecutionArtifact: artifacts.commitExecution, actor: executionActor)
                    try await requireCleanShutdown(session)
                    return try encode(XcircuiteFlowCLIPhysicalCandidateExecutionOutput(
                        actor: executionActor, execution: execution, artifacts: artifacts,
                        retention: retention, retentionArtifacts: retentionArtifacts), pretty: pretty)
                }
                try await requireCleanShutdown(session)
                return try encode(
                    XcircuiteFlowCLICandidateExecutionOutput(
                        actor: executionActor,
                        execution: execution,
                        artifacts: artifacts
                    ),
                    pretty: pretty
                )
            } catch {
                let termination = await session.shutdown()
                if case .cleanupFailed(let providerProfileIDs) = termination {
                    throw XcircuiteFlowCLIError.databaseExecutionAndCleanupFailed(
                        execution: String(describing: error),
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
            throw XcircuiteFlowCLIError.databaseBoundCandidateExecutionFailed(
                String(describing: error)
            )
        }
    }

    static func verifyDesignChange(arguments: [String]) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var dispatchRequestURL: URL?
        var runtimeConfigURL: URL?
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--dispatch-request":
                dispatchRequestURL = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--runtime-config":
                runtimeConfigURL = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return verifyDesignChangeHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let dispatchRequestURL else {
            throw XcircuiteFlowCLIError.missingOption("--dispatch-request")
        }
        guard let runtimeConfigURL else {
            throw XcircuiteFlowCLIError.missingOption("--runtime-config")
        }

        let dispatchRequest = try decodeJSONFile(
            XcircuiteVerificationDispatchRequest.self,
            from: dispatchRequestURL,
            option: "--dispatch-request"
        )
        let runtimeSpec = try loadValidatedJSONFile(
            from: runtimeConfigURL,
            option: "--runtime-config",
            loader: XcircuiteFlowRuntimeSpec.load(from:)
        )
        do {
            try runtimeSpec.validate(projectRoot: projectRoot)
            let workspaceStore = try XcircuiteWorkspaceStore(
                projectRoot: projectRoot
            )
            let runtime = try await runtimeSpec.makeRuntime(
                projectRoot: projectRoot
            )
            let dispatcher = try XcircuiteVerificationDispatcher(
                runner: runtime,
                artifactReader: workspaceStore
            )
            let dispatchResult = try await dispatcher.dispatch(
                dispatchRequest
            )
            let evidenceArtifact = try await XcircuiteVerificationEvidenceStore(
                workspaceStore: workspaceStore
            ).persist(
                dispatchResult.evidenceBinding,
                commitExecutionArtifact: dispatchRequest
                    .commitExecutionArtifact
            )
            return try encode(
                XcircuiteFlowCLICandidateVerificationOutput(
                    dispatchResult: dispatchResult,
                    evidenceArtifact: evidenceArtifact
                ),
                pretty: pretty
            )
        } catch let error as XcircuiteFlowCLIError {
            throw error
        } catch {
            throw XcircuiteFlowCLIError.candidateVerificationFailed(
                String(describing: error)
            )
        }
    }

    private static func operationRegistry(
        runtimeConfig: URL,
        projectRoot: URL,
        store: XcircuiteWorkspaceStore
    ) throws -> XcircuiteOperationRegistry {
        let runtimeSpec = try loadValidatedJSONFile(
            from: runtimeConfig,
            option: "--runtime-config",
            loader: XcircuiteFlowRuntimeSpec.load(from:)
        )
        try runtimeSpec.validate(projectRoot: projectRoot)
        return try runtimeSpec.makeOperationRegistry(mutationInputReader: store)
    }

    private static func readPhysicalRetentionIntent(at url: URL, maximumByteCount: UInt64) throws -> Data {
        guard maximumByteCount < UInt64(Int.max) else {
            throw XcircuiteFlowCLIError.invalidValue(option: "--physical-retention-intent",
                value: "The candidate payload bound cannot be represented by this host.")
        }
        let file = try FileHandle(forReadingFrom: url)
        var bytes = Data()
        do {
            // A short read is not EOF. Stop after the bound plus one refusing sentinel.
            let readLimit = Int(maximumByteCount) + 1
            while bytes.count < readLimit {
                let part = try file.read(upToCount: readLimit - bytes.count) ?? Data()
                if part.isEmpty { break }
                bytes.append(part)
            }
        } catch {
            do { try file.close() }
            catch { throw XcircuiteFlowCLIError.databaseBoundCandidateExecutionFailed("Retention intent read and close failed.") }
            throw error
        }
        try file.close()
        guard UInt64(bytes.count) <= maximumByteCount else {
            throw XcircuiteFlowCLIError.invalidValue(option: "--physical-retention-intent",
                value: "Retention intent exceeds the exact candidate payload budget.")
        }
        return bytes
    }

    static func requireCleanShutdown(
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

    private static func designChangeBinding(
        artifactID: String?,
        path: String?,
        runID: String,
        store: XcircuiteWorkspaceStore
    ) async throws -> FlowArtifactBinding? {
        guard artifactID != nil || path != nil else {
            return nil
        }
        let manifest = try await store.loadRunManifest(runID: runID)
        // Only admission writes to this directory, so an input retained under the
        // same logical identifier can never stand in for an admitted change.
        let admittedPrefix = ".xcircuite/runs/\(runID)/design-changes/"
        let matches = manifest.artifacts.filter { binding in
            guard case .local(_, _, let relativePath) = binding.availability,
                  relativePath.stringValue.hasPrefix(admittedPrefix) else {
                return false
            }
            let identifierMatches = artifactID.map {
                binding.logicalID == $0
            } ?? true
            let pathMatches = path.map { requestedPath in
                relativePath.stringValue == requestedPath
            } ?? true
            return identifierMatches && pathMatches
        }
        guard matches.count == 1, let binding = matches.first else {
            throw XcircuiteFlowCLIError.invalidValue(
                option: "--change-artifact-id/--change-path",
                value: "expected one retained binding, found \(matches.count)"
            )
        }
        return binding
    }
}
