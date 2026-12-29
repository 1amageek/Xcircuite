import CircuiteFoundation
import DesignFlowKernel
import Foundation
import Xcircuite

extension XcircuiteFlowCLICommand {
    /// Evaluates the parameter points listed by an agent or a person.
    static func runParameterSweep(
        arguments: [String],
        context: XcircuiteFlowCLIExecutionContext
    ) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var runID: String?
        var sweepURL: URL?
        var sourceNetlistArtifactID: String?
        var sourceNetlistPath: String?
        var editContextRequestPath: URL?
        var runtimeConfig: URL?
        var maximumVerificationArtifactByteCount: UInt64 = 16 * 1_024 * 1_024
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--run-id":
                runID = try parser.requiredValue(after: argument)
            case "--sweep":
                sweepURL = URL(filePath: try parser.requiredValue(after: argument))
            case "--source-netlist-artifact-id":
                sourceNetlistArtifactID = try parser.requiredValue(after: argument)
            case "--source-netlist-path":
                sourceNetlistPath = try parser.requiredValue(after: argument)
            case "--edit-context-request":
                editContextRequestPath = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--runtime-config":
                runtimeConfig = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--max-verification-artifact-bytes":
                maximumVerificationArtifactByteCount = try parser.requiredUInt64(
                    after: argument
                )
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return runParameterSweepHelpText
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
        guard let sweepURL else {
            throw XcircuiteFlowCLIError.missingOption("--sweep")
        }
        guard let editContextRequestPath else {
            throw XcircuiteFlowCLIError.missingOption("--edit-context-request")
        }
        guard let runtimeConfig else {
            throw XcircuiteFlowCLIError.missingOption("--runtime-config")
        }
        guard sourceNetlistArtifactID != nil || sourceNetlistPath != nil else {
            throw XcircuiteFlowCLIError.missingOption(
                "--source-netlist-artifact-id or --source-netlist-path"
            )
        }
        let definition: XcircuiteParameterSweepDefinition
        do {
            definition = try XcircuiteAuthoredJSONDecoder().decode(
                XcircuiteParameterSweepDefinition.self,
                from: try readInputFileData(from: sweepURL, option: "--sweep")
            )
        } catch let error as XcircuiteAuthoredJSONError {
            throw XcircuiteFlowCLIError.invalidValue(
                option: "--sweep",
                value: error.localizedDescription
            )
        }
        guard let databaseHost = context.databaseHost else {
            throw XcircuiteFlowCLIError.databaseBoundCandidateExecutionUnavailable
        }

        do {
            let workspaceStore = try XcircuiteWorkspaceStore(
                projectRoot: projectRoot
            )
            let sourceNetlist = try await retainedBinding(
                artifactID: sourceNetlistArtifactID,
                path: sourceNetlistPath,
                runID: runID,
                expectedFormat: .spice,
                store: workspaceStore
            )
            let editRequest = try decodeJSONFile(
                XcircuiteFlowCLIDatabaseEditContextRequest.self,
                from: editContextRequestPath,
                option: "--edit-context-request"
            )
            let runtimeSpec = try XcircuiteFlowRuntimeSpec.load(
                from: runtimeConfig
            )
            try runtimeSpec.validate(projectRoot: projectRoot)
            let manifest = try await workspaceStore.loadManifest()
            let workspaceID = try FlowWorkspaceID(
                rawValue: manifest.identity.projectID
            )
            let session = try await databaseHost.openWorkspace(
                projectRoot: projectRoot,
                manifest: manifest
            )
            do {
                let resolved = try await session.resolveEditContext(
                    targetMountID: editRequest.targetMountID,
                    baseRevision: editRequest.baseRevision,
                    operationID: editRequest.operationID,
                    editBudget: editRequest.editBudget,
                    resolutionBudget: editRequest.resolutionBudget,
                    resolvedAt: Date(
                        timeIntervalSince1970: editRequest.resolvedAt
                            .secondsSinceUnixEpoch
                    )
                )
                let database = try await session.handle(
                    for: editRequest.targetMountID
                )
                let result = try await XcircuiteParameterSweepRunner(
                    workspaceStore: workspaceStore
                ).run(
                    XcircuiteParameterSweepRequest(
                        runID: runID,
                        definition: definition,
                        sourceNetlistArtifact: sourceNetlist,
                        editScope: resolved.editScope,
                        runtimeSpec: runtimeSpec,
                        workspaceID: workspaceID,
                        maximumVerificationArtifactByteCount:
                            maximumVerificationArtifactByteCount
                    ),
                    using: database
                )
                try await requireCleanShutdown(session)
                return try encode(
                    result,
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

    private static func retainedBinding(
        artifactID: String?,
        path: String?,
        runID: String,
        expectedFormat: ArtifactFormat,
        store: XcircuiteWorkspaceStore
    ) async throws -> FlowArtifactBinding {
        let ledger = try await store.loadRunLedger(runID: runID)
        let retained = Set(
            ledger.runManifest.artifacts
                + ledger.artifacts
                + (ledger.plan?.stageInputs.flatMap(\.artifacts) ?? [])
                + ledger.stages.flatMap(\.artifacts)
        )
        let matches = retained.filter { binding in
            let identifierMatches = artifactID.map {
                binding.logicalID == $0
            } ?? true
            let pathMatches = path.map { binding.path == $0 } ?? true
            return identifierMatches
                && pathMatches
                && binding.format == expectedFormat
        }
        guard matches.count == 1, let binding = matches.first else {
            throw XcircuiteFlowCLIError.invalidValue(
                option: "artifact selector",
                value: "expected one retained \(expectedFormat.rawValue) binding, found \(matches.count)"
            )
        }
        let integrity = await store.verifyArtifact(binding)
        guard integrity.isVerified else {
            throw XcircuiteFlowCLIError.readFailed(
                "Artifact \(binding.logicalID) failed exact content verification."
            )
        }
        return binding
    }
}
