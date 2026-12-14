import CircuiteFoundation
import DesignFlowKernel
import Foundation
import ReleaseCore
import TapeoutEngine
import ToolQualification
import SignoffToolSupport

public struct ReleaseTapeoutFlowStageExecutor: FlowStageExecutor {
    public let stageID: String
    public let toolID: String
    private let requestInput: XcircuiteFlowInputReference
    private let geometricXOR: XcircuiteFlowStageExecutorSpec.ReleaseTapeout.GeometricXOR?
    private let injectedEngine: (any TapeoutPackaging)?
    private let support: ReleaseStageExecutionSupport

    public init(
        stageID: String = "release.tapeout",
        toolID: String = "native-release-tapeout",
        requestInput: XcircuiteFlowInputReference,
        geometricXOR: XcircuiteFlowStageExecutorSpec.ReleaseTapeout.GeometricXOR? = nil,
        engine: (any TapeoutPackaging)? = nil
    ) {
        self.stageID = stageID
        self.toolID = toolID
        self.requestInput = requestInput
        self.geometricXOR = geometricXOR
        self.injectedEngine = engine
        self.support = ReleaseStageExecutionSupport()
    }

    public func execute(
        stage: FlowStageDefinition,
        context: FlowExecutionContext
    ) async throws -> FlowStageResult {
        let cleanupOwner = context.infrastructure as? any XcircuitePendingProcessCleanupRetaining
        var cleanupReservation: UUID?
        do {
            try await context.checkCancellation()
            try support.validate(stage: stage, stageID: stageID, toolID: toolID)
            let projectRoot = try context.xcircuiteProjectRoot()
            let requestReference = try await requestInput.resolveArtifactReference(
                projectRoot: projectRoot,
                runDirectory: try context.xcircuiteRunDirectory(),
                infrastructure: context.infrastructure,
                artifactID: "release-tapeout-request",
                kind: .request,
                format: .json
            )
            let data = try await context.infrastructure.loadArtifactContent(
                for: requestReference
            )
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            var request = try decoder.decode(TapeoutRequest.self, from: data)
            guard request.runID == context.runID else {
                return support.failureResult(stageID: stage.stageID, code: "RELEASE_TAPEOUT_RUN_ID_MISMATCH", message: "Tapeout request run ID does not match the flow run.")
            }
            if let requestedProjectRoot = request.projectRoot,
               URL(fileURLWithPath: requestedProjectRoot).standardizedFileURL != projectRoot.standardizedFileURL {
                return support.failureResult(stageID: stage.stageID, code: "RELEASE_TAPEOUT_PROJECT_ROOT_MISMATCH", message: "Tapeout request project root does not match the flow context.")
            }
            request.projectRoot = projectRoot.path
            let configuredEngine: (any TapeoutPackaging)?
            if let injectedEngine {
                configuredEngine = injectedEngine
            } else if let geometricXOR {
                let qualificationReference = try await geometricXOR.qualificationInput
                    .resolveArtifactReference(
                        projectRoot: projectRoot,
                        runDirectory: try context.xcircuiteRunDirectory(),
                        infrastructure: context.infrastructure,
                        artifactID: "release-geometric-xor-qualification",
                        kind: .evidence,
                        format: .json
                    )
                let qualificationData = try await context.infrastructure.loadArtifactContent(
                    for: qualificationReference
                )
                let qualification = try ToolProcessQualificationEvidence.decodeCanonical(
                    from: qualificationData
                )
                let xorConfiguration = try GeometricXORToolConfiguration(
                    qualification: qualification,
                    qualificationBindings: [
                        try ReleaseArtifactBinding(
                            logicalID: qualificationReference.logicalID,
                            reference: qualificationReference.reference,
                            availability: qualificationReference.availability
                        ),
                    ],
                    reportOutput: geometricXOR.reportOutput,
                    arguments: geometricXOR.arguments,
                    environment: geometricXOR.environment,
                    maximumOutputByteCount: geometricXOR.maximumOutputByteCount ?? 67_108_864,
                    cleanupTimeoutSeconds: geometricXOR.cleanupTimeoutSeconds ?? 2,
                    timeoutSeconds: geometricXOR.timeoutSeconds
                )
                request.inputBindings = uniqueArtifacts(
                    request.inputBindings + [try qualificationReference.releaseBinding()]
                )
                let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
                configuredEngine = DefaultTapeoutPackaging(
                    artifactPersister: workspaceStore,
                    xorComparator: QualifiedGeometricXORExecutor(
                        configuration: xorConfiguration,
                        artifactPersister: workspaceStore
                    )
                )
            } else {
                configuredEngine = nil
            }
            let retainedRequest = try await support.persistRequest(
                try support.encodeRequest(request),
                stageID: stageID,
                artifactID: "release-tapeout-request",
                context: context
            )
            let engine: any TapeoutPackaging
            if let configuredEngine {
                engine = configuredEngine
            } else {
                let workspaceStore = try XcircuiteWorkspaceStore(
                    projectRoot: projectRoot
                )
                engine = DefaultTapeoutPackaging(artifactPersister: workspaceStore)
            }
            if geometricXOR != nil {
                guard let cleanupOwner else {
                    throw XcircuiteWorkspaceStoreError.writeFailed("Geometric XOR requires a process cleanup lifetime owner.")
                }
                cleanupReservation = try await cleanupOwner.reservePendingProcessCleanupSlot()
            }
            let engineResult = try await engine.execute(request)
            if let cleanupReservation, let cleanupOwner {
                await cleanupOwner.releasePendingProcessCleanupSlot(cleanupReservation)
            }
            cleanupReservation = nil
            let result = TapeoutResult(
                schemaVersion: engineResult.schemaVersion,
                runID: engineResult.runID,
                status: engineResult.status,
                diagnostics: engineResult.diagnostics,
                artifactBindings: engineResult.artifactBindings,
                metadata: try support.provenance(
                    engineResult.provenance,
                    retaining: retainedRequest
                ),
                payload: engineResult.payload
            )
            try await context.checkCancellation()
            let stream = injectedEngine == nil ? result.payload.streamOut : nil
            let packager = result.provenance.producer
            if let stream {
                let generation = request.streamOut
                let binding = stream.streamedArtifact
                guard stream.generatedBy == "\(generation.generatorID)@\(generation.generatorVersion)",
                      binding.descriptor == generation.output.descriptor,
                      binding.availability == .local(
                        artifactID: binding.reference.id,
                        rootID: generation.output.rootID,
                        relativePath: generation.output.relativePath
                      ),
                      result.artifactBindings.contains(binding) else {
                    return support.failureResult(
                        stageID: stageID,
                        code: "RELEASE_STREAM_MANIFEST_MISMATCH",
                        message: "Native stream output does not match its retained binding and generator."
                    )
                }
            }
            let resultBindings = try result.artifactBindings.map { binding in
                guard binding == stream?.streamedArtifact else {
                    return try binding.flowBinding(producer: packager)
                }
                let generator = try ProducerIdentity(
                    kind: .engine,
                    identifier: request.streamOut.generatorID,
                    version: request.streamOut.generatorVersion,
                    build: packager.build
                )
                return try binding.flowBinding(producer: generator)
            }
            let artifact = try await support.persistResult(
                result,
                stageID: stageID,
                artifactID: "release-tapeout-result",
                context: context,
                producer: result.provenance.producer
            )
            return support.stageResult(
                result: result,
                stageID: stageID,
                artifacts: resultBindings + [retainedRequest, artifact],
                approved: result.payload.completed
            )
        } catch let cancellationError as FlowRunCancellationError {
            if let cleanupReservation, let cleanupOwner {
                await cleanupOwner.releasePendingProcessCleanupSlot(cleanupReservation)
            }
            throw cancellationError
        } catch let error as GeometricXORProcessError {
            var secondaryIssues = [String]()
            if let issue = error.workspaceCleanupIssue { secondaryIssues.append(issue) }
            if let workspace = error.retainedWorkspace {
                secondaryIssues.append("Geometric XOR workspace retained at \(workspace.path).")
            }
            if case .executionFailed(let failure) = error.processError,
               let handle = failure.cleanupHandle {
                do { try await handle.close(timeoutSeconds: geometricXOR?.cleanupTimeoutSeconds ?? 2) }
                catch {
                    if let cleanupOwner, let cleanupReservation {
                        do {
                            try await cleanupOwner.retainPendingProcessCleanup(failure, reservation: cleanupReservation)
                        } catch {
                            secondaryIssues.append("Cleanup transfer failed: \(String(describing: error))")
                        }
                    }
                    throw XcircuitePendingProcessCleanupError(failures: [failure], secondaryIssues: secondaryIssues)
                }
            }
            if let cleanupReservation, let cleanupOwner {
                await cleanupOwner.releasePendingProcessCleanupSlot(cleanupReservation)
            }
            if let workspace = error.retainedWorkspace {
                do { try FileManager.default.removeItem(at: workspace) }
                catch { secondaryIssues.append("Workspace cleanup failed: \(String(describing: error))") }
            }
            var result = support.failureResult(stageID: stage.stageID, code: "RELEASE_TAPEOUT_PROCESS_FAILED",
                message: ([String(describing: error.processError)] + secondaryIssues).joined(separator: " "))
            if case .executionFailed(let failure) = error.processError {
                result.artifacts = try await persistRawFailure(failure, context: context)
            }
            return result
        } catch {
            if let cleanupReservation, let cleanupOwner {
                await cleanupOwner.releasePendingProcessCleanupSlot(cleanupReservation)
            }
            return support.failureResult(stageID: stage.stageID, code: "RELEASE_TAPEOUT_EXECUTION_ERROR", message: error.localizedDescription)
        }
    }

    private func persistRawFailure(_ failure: TimedProcessFailure,
        context: FlowExecutionContext) async throws -> [FlowArtifactBinding] {
        let output = try await context.persistArtifact(failure.standardOutputData,
            artifactID: "release-xor-process-stdout", stageID: stageID,
            fileName: "process-stdout.bin", kind: .log, format: .unknown, mode: .replaceable)
        let error = try await context.persistArtifact(failure.standardErrorData,
            artifactID: "release-xor-process-stderr", stageID: stageID,
            fileName: "process-stderr.bin", kind: .log, format: .unknown, mode: .replaceable)
        return [output, error]
    }

    private func uniqueArtifacts(
        _ artifacts: [ReleaseArtifactBinding]
    ) -> [ReleaseArtifactBinding] {
        Array(Set(artifacts)).sorted(by: {
            if $0.logicalID != $1.logicalID {
                return $0.logicalID < $1.logicalID
            }
            return $0.reference.id.description < $1.reference.id.description
        })
    }
}
