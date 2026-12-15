import CircuiteFoundation
import DesignFlowKernel
import Foundation
import PEXEngine
import SignoffToolSupport

public struct PEXFlowStageExecutor: FlowStageExecutor {
    public let stageID: String
    public let toolID: String
    private let layoutInput: XcircuiteFlowInputReference
    private let layoutFormat: LayoutFormat
    private let sourceNetlistInput: XcircuiteFlowInputReference
    private let sourceNetlistFormat: NetlistFormat
    private let topCell: String
    private let corners: [PEXCorner]
    private let technology: XcircuitePEXTechnologySpec
    private let technologyByCorner: [String: XcircuitePEXTechnologySpec]
    private let processProfile: PEXProcessProfileReference?
    private let nativeInput: XcircuitePEXNativeInputSpec?
    private let directNativeInput: PEXNativeInputReference?
    private let backendSelection: PEXBackendSelection
    private let options: PEXRunOptions
    private let staSPEFCornerID: PEXCornerID?
    private let engine: any PEXEngine.PEXRunning
    private let artifactBuilder: StageArtifactReferenceBuilder

    public init(
        stageID: String,
        toolID: String,
        request: PEXRunRequest,
        engine: any PEXEngine.PEXRunning
    ) {
        self.stageID = stageID
        self.toolID = toolID
        self.layoutInput = .path(request.layoutURL.path(percentEncoded: false))
        self.layoutFormat = request.layoutFormat
        self.sourceNetlistInput = .path(request.sourceNetlistURL.path(percentEncoded: false))
        self.sourceNetlistFormat = request.sourceNetlistFormat
        self.topCell = request.topCell
        self.corners = request.corners
        self.technology = Self.technologySpec(from: request.technology)
        self.technologyByCorner = request.technologyByCorner.mapValues { Self.technologySpec(from: $0) }
        self.processProfile = request.processProfile
        self.nativeInput = nil
        self.directNativeInput = request.nativeInput
        self.backendSelection = request.backendSelection
        self.options = request.options
        self.staSPEFCornerID = nil
        self.engine = engine
        self.artifactBuilder = StageArtifactReferenceBuilder()
    }

    public static func production(
        stageID: String,
        layoutInput: XcircuiteFlowInputReference,
        layoutFormat: LayoutFormat,
        sourceNetlistInput: XcircuiteFlowInputReference,
        sourceNetlistFormat: NetlistFormat = .spice,
        topCell: String,
        corners: [PEXCorner],
        technology: XcircuitePEXTechnologySpec,
        technologyByCorner: [String: XcircuitePEXTechnologySpec] = [:],
        processProfile: PEXProcessProfileReference? = nil,
        nativeInput: XcircuitePEXNativeInputSpec? = nil,
        backendSelection: PEXBackendSelection,
        options: PEXRunOptions = .default,
        staSPEFCornerID: PEXCornerID? = nil
    ) -> PEXFlowStageExecutor {
        PEXFlowStageExecutor(
            stageID: stageID,
            toolID: SignoffToolDescriptors.pexToolID(
                backendID: backendSelection.backendID
            ),
            layoutInput: layoutInput,
            layoutFormat: layoutFormat,
            sourceNetlistInput: sourceNetlistInput,
            sourceNetlistFormat: sourceNetlistFormat,
            topCell: topCell,
            corners: corners,
            technology: technology,
            technologyByCorner: technologyByCorner,
            processProfile: processProfile,
            nativeInput: nativeInput,
            backendSelection: backendSelection,
            options: options,
            staSPEFCornerID: staSPEFCornerID,
            engine: DefaultPEXEngine.withDefaults()
        )
    }

    public init(
        stageID: String,
        toolID: String,
        layoutInput: XcircuiteFlowInputReference,
        layoutFormat: LayoutFormat,
        sourceNetlistInput: XcircuiteFlowInputReference,
        sourceNetlistFormat: NetlistFormat = .spice,
        topCell: String,
        corners: [PEXCorner],
        technology: XcircuitePEXTechnologySpec,
        technologyByCorner: [String: XcircuitePEXTechnologySpec] = [:],
        processProfile: PEXProcessProfileReference? = nil,
        nativeInput: XcircuitePEXNativeInputSpec? = nil,
        backendSelection: PEXBackendSelection,
        options: PEXRunOptions = .default,
        staSPEFCornerID: PEXCornerID? = nil,
        engine: any PEXEngine.PEXRunning
    ) {
        self.stageID = stageID
        self.toolID = toolID
        self.layoutInput = layoutInput
        self.layoutFormat = layoutFormat
        self.sourceNetlistInput = sourceNetlistInput
        self.sourceNetlistFormat = sourceNetlistFormat
        self.topCell = topCell
        self.corners = corners
        self.technology = technology
        self.technologyByCorner = technologyByCorner
        self.processProfile = processProfile
        self.nativeInput = nativeInput
        self.directNativeInput = nil
        self.backendSelection = backendSelection
        self.options = options
        self.staSPEFCornerID = staSPEFCornerID
        self.engine = engine
        self.artifactBuilder = StageArtifactReferenceBuilder()
    }

    public func execute(
        stage: FlowStageDefinition,
        context: FlowExecutionContext
    ) async throws -> FlowStageResult {
        do {
            try await context.checkCancellation()
            try validate(stage: stage)
            if let staSPEFCornerID, corners.filter({ $0.id == staSPEFCornerID }).count != 1 {
                return failureResult(
                    stageID: stage.stageID,
                    code: "PEX_STA_CORNER_INVALID",
                    message: "The selected STA corner must occur exactly once in the PEX request."
                )
            }
            let rawDirectory = try context.xcircuiteRunDirectory()
                .appending(path: "stages")
                .appending(path: stage.stageID)
                .appending(path: "raw")
            try FileManager.default.createDirectory(at: rawDirectory, withIntermediateDirectories: true)
            try await context.checkCancellation()

            let prepared = try await preparedRequest(
                context: context,
                workingDirectory: rawDirectory
            )
            let request = prepared.request
            try await XcircuiteCandidateStageInputConsumer()
                .recordConsumptionIfRequired(
                    of: prepared.consumedReferences,
                    stageID: stage.stageID,
                    context: context
                )
            let requestArtifact = try await context.persistJSONArtifact(
                request,
                artifactID: "pex-request",
                stageID: stageID,
                fileName: "pex-request.json",
                role: .input,
                kind: .request,
                mode: .immutable
            )
            try await context.checkCancellation()
            let runResult = try await FlowExecutionCancellationProbe.withControl(context: context) { control in
                do {
                    return try await engine.run(request,
                        cancellationCheck: FlowExecutionCancellationProbe.cancellationCheck(control: control))
                } catch let cleanup as PEXProcessCleanupFailure {
                    throw TimedProcessError.executionFailed(cleanup.processFailure)
                }
            }
            guard runResult.provenance.producer.identifier == toolID else {
                throw XcircuiteRuntimeError.invalidConfiguration(
                    "PEX result producer \(runResult.provenance.producer.identifier) does not match stage tool \(toolID)."
                )
            }
            if let expectedProducer = backendSelection.expectedProducer,
               runResult.provenance.producer != expectedProducer {
                throw XcircuiteRuntimeError.invalidConfiguration(
                    "PEX result producer does not match the configured executable identity."
                )
            }
            try await context.checkCancellation()
            let resultArtifact = try await context.persistJSONArtifact(
                runResult,
                artifactID: "pex-run-result",
                stageID: stageID,
                fileName: "pex-run-result.json",
                producer: runResult.provenance.producer,
                mode: .replaceable
            )
            let artifactCompleteness = try artifactCompletenessReport(
                from: runResult,
                projectRoot: try context.xcircuiteProjectRoot()
            )
            let pexDiagnostics = flowDiagnostics(
                from: runResult,
                artifactCompleteness: artifactCompleteness
            )
            if let blockedKind = blockedErrorKind(from: runResult) {
                var artifacts = try await artifactReferences(
                    from: runResult,
                    summaryURL: nil,
                    context: context
                )
                artifacts.append(contentsOf: prepared.inputArtifacts)
                artifacts.append(requestArtifact)
                artifacts.append(resultArtifact)
                let flowArtifactGate = StageArtifactManifestCoverageGateBuilder().pexGate(
                    manifestURL: runResult.manifestURL,
                    artifacts: artifacts,
                    projectRoot: try context.xcircuiteProjectRoot()
                )
                let artifactIntegrityGate = StageArtifactIntegrityGateBuilder().gate(
                    for: artifacts,
                    projectRoot: try context.xcircuiteProjectRoot()
                )
                let blockedDiagnostic = FlowDiagnostic(
                    severity: .error,
                    code: diagnosticCode(for: blockedKind),
                    message: blockedMessage(for: runResult, kind: blockedKind)
                )
                let diagnostics = [blockedDiagnostic]
                    + pexDiagnostics
                    + flowArtifactGate.diagnostics
                    + artifactIntegrityGate.diagnostics
                return FlowStageResult(
                    stageID: stage.stageID,
                    status: .blocked,
                    diagnostics: diagnostics,
                    gates: [
                        FlowGateResult(
                            gateID: "pex",
                            status: .blocked,
                            diagnostics: [blockedDiagnostic] + pexDiagnostics
                        ),
                        FlowGateResult(
                            gateID: "pex-artifacts",
                            status: gateStatus(from: artifactCompleteness.status),
                            diagnostics: artifactDiagnostics(from: artifactCompleteness)
                        ),
                        flowArtifactGate,
                        artifactIntegrityGate,
                    ],
                    artifacts: artifacts
                )
            }
            let persistedSummary = try persistSummaryArtifact(
                from: runResult,
                projectRoot: try context.xcircuiteProjectRoot()
            )
            try await context.checkCancellation()
            var artifacts = try await artifactReferences(
                from: runResult,
                summaryURL: persistedSummary.url,
                context: context
            )
            artifacts.append(contentsOf: prepared.inputArtifacts)
            artifacts.append(requestArtifact)
            artifacts.append(resultArtifact)
            let overallGateStatus = gateStatus(
                runStatus: runResult.status,
                artifactCompletenessStatus: artifactCompleteness.status
            )
            let preEnvelopeArtifactIntegrityGate = StageArtifactIntegrityGateBuilder().gate(
                for: artifacts,
                projectRoot: try context.xcircuiteProjectRoot()
            )
            let preEnvelopeFlowArtifactGate = StageArtifactManifestCoverageGateBuilder().pexGate(
                manifestURL: runResult.manifestURL,
                artifacts: artifacts,
                projectRoot: try context.xcircuiteProjectRoot()
            )
            if preEnvelopeArtifactIntegrityGate.status != .passed {
                let diagnostics = pexDiagnostics
                    + preEnvelopeFlowArtifactGate.diagnostics
                    + preEnvelopeArtifactIntegrityGate.diagnostics
                return FlowStageResult(
                    stageID: stage.stageID,
                    status: .failed,
                    diagnostics: diagnostics,
                    gates: [
                        FlowGateResult(
                            gateID: "pex",
                            status: overallGateStatus,
                            diagnostics: pexDiagnostics
                        ),
                        FlowGateResult(
                            gateID: "pex-artifacts",
                            status: gateStatus(from: artifactCompleteness.status),
                            diagnostics: artifactDiagnostics(from: artifactCompleteness)
                        ),
                        preEnvelopeFlowArtifactGate,
                        preEnvelopeArtifactIntegrityGate,
                    ],
                    artifacts: artifacts
                )
            }
            let envelopeArtifact = try await PEXSummaryEnvelopeBuilder().envelopeReference(
                summary: persistedSummary.summary,
                summaryArtifactID: "pex-summary",
                stageArtifacts: artifacts,
                gateStatus: overallGateStatus,
                diagnostics: pexDiagnostics,
                stageID: stage.stageID,
                toolID: toolID,
                producer: runResult.provenance.producer,
                context: context
            )
            artifacts.append(envelopeArtifact)
            let artifactIntegrityGate = StageArtifactIntegrityGateBuilder().gate(
                for: artifacts,
                projectRoot: try context.xcircuiteProjectRoot()
            )
            let flowArtifactGate = preEnvelopeFlowArtifactGate
            let diagnostics = pexDiagnostics
                + flowArtifactGate.diagnostics
                + artifactIntegrityGate.diagnostics
            let stageStatus: FlowStageStatus = overallGateStatus == .passed
                && flowArtifactGate.status == .passed
                && artifactIntegrityGate.status == .passed
                ? .succeeded
                : .failed

            return FlowStageResult(
                stageID: stage.stageID,
                status: stageStatus,
                diagnostics: diagnostics,
                gates: [
                    FlowGateResult(
                        gateID: "pex",
                        status: overallGateStatus,
                        diagnostics: pexDiagnostics
                    ),
                    FlowGateResult(
                        gateID: "pex-artifacts",
                        status: gateStatus(from: artifactCompleteness.status),
                        diagnostics: artifactDiagnostics(from: artifactCompleteness)
                    ),
                    flowArtifactGate,
                    artifactIntegrityGate,
                ],
                artifacts: artifacts
            )
        } catch let cancellationError as FlowRunCancellationError {
            throw cancellationError
        } catch XcircuiteCandidateStageInputConsumptionError.consumedInputsMismatch {
            return failureResult(
                stageID: stage.stageID,
                code: "PEX_CANDIDATE_INPUTS_MISMATCH",
                message: "PEX consumed original inputs do not match the exact declared candidate input descriptors and order."
            )
        } catch let error as PEXError {
            return pexErrorResult(stageID: stage.stageID, error: error)
        } catch let error as XcircuiteRuntimeError {
            switch error {
            case .artifactOutsideProject:
                return failureResult(
                    stageID: stage.stageID,
                    code: "PEX_ARTIFACT_OUTPUT_OUTSIDE_PROJECT",
                    message: error.localizedDescription
                )
            default:
                return failureResult(
                    stageID: stage.stageID,
                    code: "PEX_EXECUTION_ERROR",
                    message: error.localizedDescription
                )
            }
        } catch {
            return failureResult(
                stageID: stage.stageID,
                code: "PEX_EXECUTION_ERROR",
                message: error.localizedDescription
            )
        }
    }

    private func failureResult(stageID: String, code: String, message: String) -> FlowStageResult {
        let diagnostic = FlowDiagnostic(
            severity: .error,
            code: code,
            message: message
        )
        return FlowStageResult(
            stageID: stageID,
            status: .failed,
            diagnostics: [diagnostic],
            gates: [
                FlowGateResult(
                    gateID: "pex",
                    status: .failed,
                    diagnostics: [diagnostic]
                ),
            ]
        )
    }

    private func pexErrorResult(
        stageID: String,
        error: PEXError
    ) -> FlowStageResult {
        let diagnostic = FlowDiagnostic(
            severity: .error,
            code: diagnosticCode(for: error.kind),
            message: error.description
        )
        let status: FlowStageStatus = isBlocked(error.kind) ? .blocked : .failed
        let gateStatus: FlowGateStatus = isBlocked(error.kind) ? .blocked : .failed
        return FlowStageResult(
            stageID: stageID,
            status: status,
            diagnostics: [diagnostic],
            gates: [
                FlowGateResult(
                    gateID: "pex",
                    status: gateStatus,
                    diagnostics: [diagnostic]
                ),
            ]
        )
    }

    private func blockedErrorKind(from result: PEXRunResult) -> PEXErrorKind? {
        if let failureKind = result.artifactManifest.corners
            .compactMap({ $0.failure?.failureKind })
            .first(where: isBlocked)
        {
            return failureKind
        }
        if result.extractorRun?.readiness.status == .blocked {
            return .adapterUnavailable
        }
        return nil
    }

    private func blockedMessage(
        for result: PEXRunResult,
        kind: PEXErrorKind
    ) -> String {
        if let failure = result.artifactManifest.corners
            .compactMap(\.failure)
            .first(where: { $0.failureKind == kind })
        {
            return failure.message
        }
        if let readiness = result.extractorRun?.readiness {
            return readiness.reason
        }
        return "PEX backend is unavailable."
    }

    private func isBlocked(_ kind: PEXErrorKind) -> Bool {
        switch kind {
        case .adapterUnavailable, .technologyResolutionFailed:
            true
        case .invalidInput, .backendExecutionFailed, .timedOut, .cancelled, .parseFailed,
             .irValidationFailed, .persistenceFailed, .internalInvariantViolation:
            false
        }
    }

    private func diagnosticCode(for kind: PEXErrorKind) -> String {
        switch kind {
        case .adapterUnavailable:
            "PEX_BACKEND_UNAVAILABLE"
        case .technologyResolutionFailed:
            "PEX_TECHNOLOGY_BLOCKED"
        case .invalidInput:
            "PEX_INPUT_INVALID"
        case .backendExecutionFailed:
            "PEX_BACKEND_EXECUTION_FAILED"
        case .timedOut:
            "PEX_EXECUTION_TIMED_OUT"
        case .cancelled:
            "PEX_EXECUTION_CANCELLED"
        case .parseFailed:
            "PEX_PARSE_FAILED"
        case .irValidationFailed:
            "PEX_IR_VALIDATION_FAILED"
        case .persistenceFailed:
            "PEX_PERSISTENCE_FAILED"
        case .internalInvariantViolation:
            "PEX_INTERNAL_INVARIANT_FAILED"
        }
    }

    private func preparedRequest(
        context: FlowExecutionContext,
        workingDirectory: URL
    ) async throws -> (request: PEXRunRequest, inputArtifacts: [FlowArtifactBinding], consumedReferences: [ArtifactReference]) {
        let projectRoot = try context.xcircuiteProjectRoot()
        let runDirectory = try context.xcircuiteRunDirectory()
        let layoutReference = try await layoutInput.resolveArtifactReference(
            projectRoot: projectRoot,
            runDirectory: runDirectory,
            infrastructure: context.infrastructure,
            artifactID: "pex-layout-input",
            kind: .layout,
            format: try artifactFormat(for: layoutFormat)
        )
        let sourceNetlistReference = try await sourceNetlistInput.resolveArtifactReference(
            projectRoot: projectRoot,
            runDirectory: runDirectory,
            infrastructure: context.infrastructure,
            artifactID: "pex-source-netlist-input",
            kind: .netlist,
            format: try artifactFormat(for: sourceNetlistFormat)
        )
        let capturedNative: (reference: PEXNativeInputReference, artifacts: [FlowArtifactBinding], consumedReferences: [ArtifactReference])?
        if let nativeInput {
            capturedNative = try await nativeInput.capture(context: context, stageID: stageID)
        } else if let directNativeInput {
            capturedNative = try await PEXNativeFlowInputCapture.capture(directNativeInput, context: context, stageID: stageID)
        } else {
            capturedNative = nil
        }
        var inputs = capturedNative?.artifacts ?? []
        var consumed = [layoutReference.reference, sourceNetlistReference.reference] + (capturedNative?.consumedReferences ?? [])
        let resolvedTechnology: TechnologyInput
        var cornerTechnologies: [String: TechnologyInput] = [:]
        if backendSelection.backendID == "native" {
            let captured = try await technology.captureNativeInput(context: context, stageID: stageID, artifactID: "pex-technology-input")
            resolvedTechnology = captured.input
            if let artifact = captured.artifact { inputs.append(artifact) }
            if let reference = captured.consumedReference { consumed.append(reference) }
            for (index, cornerID) in technologyByCorner.keys.sorted().enumerated() {
                guard let spec = technologyByCorner[cornerID] else { continue }
                let corner = try await spec.captureNativeInput(context: context, stageID: stageID, artifactID: "pex-technology-corner-\(index)-input")
                cornerTechnologies[cornerID] = corner.input
                if let artifact = corner.artifact { inputs.append(artifact) }
                if let reference = corner.consumedReference { consumed.append(reference) }
            }
        } else {
            resolvedTechnology = try await technology.makeTechnologyInput(
                projectRoot: projectRoot, runDirectory: runDirectory, infrastructure: context.infrastructure
            )
            cornerTechnologies = try await resolvedTechnologyByCorner(
                projectRoot: projectRoot, runDirectory: runDirectory, infrastructure: context.infrastructure
            )
        }
        let request = PEXRunRequest(
            layoutURL: try layoutReference.localLocator().location.resolvedFileURL(relativeTo: projectRoot),
            layoutFormat: layoutFormat,
            sourceNetlistURL: try sourceNetlistReference.localLocator().location.resolvedFileURL(relativeTo: projectRoot),
            sourceNetlistFormat: sourceNetlistFormat,
            topCell: topCell,
            corners: corners,
            technology: resolvedTechnology,
            technologyByCorner: cornerTechnologies,
            nativeInput: capturedNative?.reference,
            processProfile: processProfile,
            backendSelection: backendSelection,
            options: options,
            workingDirectory: workingDirectory,
            executionInputArtifacts: try uniqueReferences([layoutReference.reference, sourceNetlistReference.reference] + inputs.map(\.reference))
        )
        return (request, inputs, try uniqueReferences(consumed))
    }

    private func uniqueReferences(_ references: [ArtifactReference]) throws -> [ArtifactReference] {
        var byID: [ArtifactID: ArtifactReference] = [:]
        var result: [ArtifactReference] = []
        for reference in references {
            if let existing = byID[reference.id] {
                guard existing == reference else {
                    throw PEXError.invalidInput("Reused PEX input content has conflicting artifact descriptors")
                }
            } else {
                byID[reference.id] = reference
                result.append(reference)
            }
        }
        return result
    }

    private func artifactFormat(for format: LayoutFormat) throws -> ArtifactFormat {
        switch format {
        case .gds: .gdsii
        case .oas: .oasis
        case .def: .def
        }
    }

    private func artifactFormat(for format: NetlistFormat) throws -> ArtifactFormat {
        switch format {
        case .spice: .spice
        case .cdl: try ArtifactFormat(rawValue: "cdl")
        case .verilog: .verilog
        }
    }

    private static func technologySpec(from input: TechnologyInput) -> XcircuitePEXTechnologySpec {
        switch input {
        case .jsonFile(let url):
            .jsonFile(path: url.path(percentEncoded: false))
        case .inline(let technology):
            .inline(technology)
        }
    }

    private func resolvedTechnologyByCorner(
        projectRoot: URL,
        runDirectory: URL,
        infrastructure: any FlowRunInfrastructure
    ) async throws -> [String: TechnologyInput] {
        var resolved: [String: TechnologyInput] = [:]
        for cornerID in technologyByCorner.keys.sorted() {
            guard let technology = technologyByCorner[cornerID] else {
                continue
            }
            resolved[cornerID] = try await technology.makeTechnologyInput(
                projectRoot: projectRoot,
                runDirectory: runDirectory,
                infrastructure: infrastructure
            )
        }
        return resolved
    }

    private func validate(stage: FlowStageDefinition) throws {
        try PEXNativeFlowInputCapture.validateSelection(
            backendID: backendSelection.backendID, corners: corners,
            hasNativeInput: nativeInput != nil || directNativeInput != nil
        )
        try nativeInput?.validate()
        guard stage.stageID == stageID else {
            throw XcircuiteRuntimeError.stageMismatch(expected: stageID, actual: stage.stageID)
        }
        let validator = FlowIdentifierValidator()
        try validator.validate(stage.stageID, kind: .stageID)
        try validator.validate(toolID, kind: .toolID)
    }

    private func artifactReferences(
        from result: PEXRunResult,
        summaryURL: URL?,
        context: FlowExecutionContext
    ) async throws -> [FlowArtifactBinding] {
        let pexRunDirectory = result.manifestURL.deletingLastPathComponent()
        var artifacts = [
            try artifactBuilder.reference(
                for: result.manifestURL,
                projectRoot: try context.xcircuiteProjectRoot(),
                kind: .report,
                format: .json,
                producer: result.provenance.producer
            ),
        ]
        if let summaryURL {
            artifacts.append(try artifactBuilder.reference(
                for: summaryURL,
                projectRoot: try context.xcircuiteProjectRoot(),
                artifactID: "pex-summary",
                kind: .report,
                format: .json,
                producer: result.provenance.producer
            ))
        }

        let timingRecord: PEXArtifactRecord?
        if let staSPEFCornerID, result.status == .success {
            let records = result.artifactManifest.artifacts(kind: .spefRoundTrip, cornerID: staSPEFCornerID)
            guard records.count == 1, let record = records.first, record.availability == .available else {
                throw XcircuiteRuntimeError.invalidConfiguration("STA requires one available SPEF for the selected PEX corner.")
            }
            timingRecord = record
        } else {
            timingRecord = nil
        }
        for artifact in result.artifactManifest.artifacts where artifact.availability == .available {
            let url = pexRunDirectory.appending(path: artifact.relativePath.stringValue)
            guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
                if artifact.id == timingRecord?.id {
                    throw XcircuiteRuntimeError.invalidConfiguration("The selected SPEF is missing.")
                }
                continue
            }
            let reference = try artifactReference(
                for: artifact,
                url: url,
                context: context
            )
            artifacts.append(reference)
            if artifact.descriptor.kind.rawValue == PEXArtifactKind.spefRoundTrip.foundationRawValue {
                // Keep the canonical consumer view as its existing immutable materialization;
                // the producer-owned record retains its original availability and descriptor.
                let content = try Data(contentsOf: url, options: [.mappedIfSafe])
                artifacts.append(try await context.persistArtifact(
                    content,
                    artifactID: "canonical-\(reference.artifactID)",
                    stageID: stageID,
                    directory: "canonical",
                    fileName: url.lastPathComponent,
                    role: .primary,
                    kind: .parasitics,
                    format: .spef,
                    producer: reference.producer,
                    mode: .immutable
                ))
                if artifact.id == timingRecord?.id {
                    try await context.checkCancellation()
                    let corners = result.cornerResults.filter { $0.cornerID == artifact.cornerID }
                    guard corners.count == 1, let corner = corners.first,
                          corner.status == .success, let ir = corner.ir else {
                        throw XcircuiteRuntimeError.invalidConfiguration("STA requires a single successful PEX corner with IR.")
                    }
                    let replay = try SPEFWriter().write(ir)
                    guard content.elementsEqual(replay.utf8) else {
                        throw XcircuiteRuntimeError.invalidConfiguration("The captured SPEF differs from the selected corner IR.")
                    }
                    try await context.checkCancellation()
                    let writer = SPEFWriter(options: .init(terminalTokenProfile: .canonical))
                    let timing = try writer.write(ir)
                    try await context.checkCancellation()
                    let binding = try await context.persistArtifact(
                        Data(timing.utf8),
                        artifactID: "sta-\(reference.artifactID)",
                        stageID: stageID,
                        directory: "sta",
                        fileName: url.lastPathComponent,
                        role: .primary,
                        kind: .parasitics,
                        format: .spef,
                        producer: reference.producer,
                        mode: .immutable
                    )
                    artifacts.append(binding)
                }
            }
        }
        return artifacts
    }

    private func artifactReference(
        for artifact: PEXArtifactRecord,
        url: URL,
        context: FlowExecutionContext
    ) throws -> FlowArtifactBinding {
        guard let declaredReference = artifact.reference else {
            throw XcircuiteRuntimeError.invalidConfiguration(
                "Available PEX artifact \(artifact.id.rawValue) has no canonical reference."
            )
        }
        let binding = try artifactBuilder.reference(
            for: url,
            projectRoot: try context.xcircuiteProjectRoot(),
            artifactID: artifact.id.rawValue,
            role: artifact.descriptor.role,
            kind: artifact.descriptor.kind,
            format: artifact.descriptor.format,
            producer: artifact.producer
        )
        guard binding.reference == declaredReference else {
            throw XcircuiteRuntimeError.invalidConfiguration(
                "PEX artifact \(artifact.id.rawValue) content does not match its manifest identity."
            )
        }
        return binding
    }

    private func lexicalProjectRelativePath(for url: URL, projectRoot: URL) throws -> String {
        let rootPath = normalizedDirectoryPath(
            projectRoot.standardizedFileURL.path(percentEncoded: false)
        )
        let artifactPath = normalizedDirectoryPath(
            url.standardizedFileURL.path(percentEncoded: false)
        )
        guard artifactPath != rootPath, artifactPath.hasPrefix(rootPath + "/") else {
            throw XcircuiteRuntimeError.artifactOutsideProject(
                path: artifactPath,
                projectRoot: rootPath
            )
        }
        return String(artifactPath.dropFirst(rootPath.count + 1))
    }

    private func normalizedDirectoryPath(_ path: String) -> String {
        var result = path
        while result.count > 1, result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }

    private func persistSummaryArtifact(
        from result: PEXRunResult,
        projectRoot: URL
    ) throws -> (summary: PEXRunSummaryReport, url: URL) {
        let outputDirectory = try StageArtifactOutputPathGuard()
            .validateOutputDirectory(for: result.manifestURL, projectRoot: projectRoot)
        let summary = try PEXRunSummaryBuilder().build(
            manifestURL: result.manifestURL,
            topNets: 10
        )
        let summaryURL = outputDirectory
            .appending(path: "pex-summary.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(summary)
        try data.write(to: summaryURL, options: .atomic)
        return (summary, summaryURL)
    }

    private func artifactCompletenessReport(
        from result: PEXRunResult,
        projectRoot: URL
    ) throws -> PEXArtifactCompletenessReport {
        _ = try StageArtifactOutputPathGuard()
            .validateOutputDirectory(for: result.manifestURL, projectRoot: projectRoot)
        return try PEXArtifactResolver(manifestURL: result.manifestURL).completenessReport()
    }

    private func gateStatus(
        runStatus: PEXRunStatus,
        artifactCompletenessStatus: PEXArtifactCompletenessStatus
    ) -> FlowGateStatus {
        let artifactStatus = gateStatus(from: artifactCompletenessStatus)
        guard artifactStatus == .passed else {
            return artifactStatus
        }
        return gateStatus(from: runStatus)
    }

    private func gateStatus(from status: PEXRunStatus) -> FlowGateStatus {
        switch status {
        case .success:
            .passed
        case .partialSuccess:
            .incomplete
        case .failed:
            .failed
        }
    }

    private func gateStatus(from status: PEXArtifactCompletenessStatus) -> FlowGateStatus {
        switch status {
        case .complete:
            .passed
        case .incomplete:
            .incomplete
        case .invalid:
            .failed
        }
    }

    private func flowDiagnostics(
        from result: PEXRunResult,
        artifactCompleteness: PEXArtifactCompletenessReport
    ) -> [FlowDiagnostic] {
        var diagnostics = result.warnings.map { warning in
            FlowDiagnostic(
                severity: .warning,
                code: "PEX_WARNING",
                message: warning.message
            )
        }
        for corner in result.cornerResults where corner.status == .failed {
            diagnostics.append(FlowDiagnostic(
                severity: .error,
                code: "PEX_CORNER_FAILED",
                message: "PEX failed for corner \(corner.cornerID.value)."
            ))
        }
        diagnostics.append(contentsOf: artifactDiagnostics(from: artifactCompleteness))
        return diagnostics
    }

    private func artifactDiagnostics(from report: PEXArtifactCompletenessReport) -> [FlowDiagnostic] {
        report.issues.map { issue in
            FlowDiagnostic(
                severity: flowSeverity(for: issue, reportStatus: report.status),
                code: "PEX_ARTIFACT_\(issue.kind.rawValue)",
                message: artifactDiagnosticMessage(for: issue)
            )
        }
    }

    private func flowSeverity(
        for issue: PEXArtifactCompletenessIssue,
        reportStatus: PEXArtifactCompletenessStatus
    ) -> FlowDiagnosticSeverity {
        switch reportStatus {
        case .complete:
            .info
        case .incomplete:
            issue.kind == .failedCorner ? .error : .warning
        case .invalid:
            .error
        }
    }

    private func artifactDiagnosticMessage(for issue: PEXArtifactCompletenessIssue) -> String {
        var parts = [issue.message]
        if let artifactID = issue.artifactID {
            parts.append("artifact=\(artifactID)")
        }
        if let cornerID = issue.cornerID {
            parts.append("corner=\(cornerID.value)")
        }
        if let location = issue.location {
            parts.append("path=\(location.stringValue)")
        }
        return parts.joined(separator: " ")
    }
}
