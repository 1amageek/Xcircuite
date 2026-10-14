import Foundation
import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import LogicIR
import LogicDesignSerialization
import RTLVerificationCore
import RTLVerificationEngine
import TimingCore
import ToolQualification

public struct RTLVerificationFlowStageExecutor: FlowStageExecutor {
    public let stageID: String
    public let toolID: String
    private let analysis: RTLVerificationAnalysis
    private let rtlInput: XcircuiteFlowInputReference
    private let additionalRTLInputs: [XcircuiteFlowInputReference]
    private let referenceInput: XcircuiteFlowInputReference?
    private let additionalReferenceInputs: [XcircuiteFlowInputReference]
    private let constraintsInput: XcircuiteFlowInputReference?
    private let evidenceInput: XcircuiteFlowInputReference?
    private let pdkInput: XcircuiteFlowInputReference?
    private let topModuleName: String
    private let policy: RTLVerificationPolicy
    private let frontend: RTLVerificationFrontendOptions
    private let proofView: RTLVerificationProofView
    private let assumptions: [RTLVerificationAssumption]
    private let engine: (any RTLVerificationExecuting)?
    private let oracleToolID: String?
    private let oracleAdditionalArguments: [String]
    private let oracleTimeoutSeconds: TimeInterval
    private let oracleExecutor: (any RTLVerificationOracleExecuting)?
    private let oracleEvidenceBuilder: (any RTLVerificationOracleEvidenceBuilding)?

    public init(
        stageID: String,
        toolID: String = "native-rtl-verification",
        analysis: RTLVerificationAnalysis,
        rtlInput: XcircuiteFlowInputReference,
        additionalRTLInputs: [XcircuiteFlowInputReference] = [],
        referenceInput: XcircuiteFlowInputReference? = nil,
        additionalReferenceInputs: [XcircuiteFlowInputReference] = [],
        constraintsInput: XcircuiteFlowInputReference? = nil,
        evidenceInput: XcircuiteFlowInputReference? = nil,
        pdkInput: XcircuiteFlowInputReference? = nil,
        topModuleName: String,
        policy: RTLVerificationPolicy = RTLVerificationPolicy(),
        frontend: RTLVerificationFrontendOptions = RTLVerificationFrontendOptions(),
        proofView: RTLVerificationProofView = .rtlToRtlStructural,
        assumptions: [RTLVerificationAssumption] = [],
        engine: (any RTLVerificationExecuting)? = nil,
        oracleToolID: String? = nil,
        oracleAdditionalArguments: [String] = [],
        oracleTimeoutSeconds: TimeInterval = 60,
        oracleExecutor: (any RTLVerificationOracleExecuting)? = nil,
        oracleEvidenceBuilder: (any RTLVerificationOracleEvidenceBuilding)? = nil
    ) {
        self.stageID = stageID
        self.toolID = toolID
        self.analysis = analysis
        self.rtlInput = rtlInput
        self.additionalRTLInputs = additionalRTLInputs
        self.referenceInput = referenceInput
        self.additionalReferenceInputs = additionalReferenceInputs
        self.constraintsInput = constraintsInput
        self.evidenceInput = evidenceInput
        self.pdkInput = pdkInput
        self.topModuleName = topModuleName
        self.policy = policy
        self.frontend = frontend
        self.proofView = proofView
        self.assumptions = assumptions
        self.engine = engine
        self.oracleToolID = oracleToolID
        self.oracleAdditionalArguments = oracleAdditionalArguments
        self.oracleTimeoutSeconds = oracleTimeoutSeconds
        self.oracleExecutor = oracleExecutor
        self.oracleEvidenceBuilder = oracleEvidenceBuilder
    }

    public static func native(
        analysis: RTLVerificationAnalysis,
        rtlInput: XcircuiteFlowInputReference,
        additionalRTLInputs: [XcircuiteFlowInputReference] = [],
        referenceInput: XcircuiteFlowInputReference? = nil,
        additionalReferenceInputs: [XcircuiteFlowInputReference] = [],
        constraintsInput: XcircuiteFlowInputReference? = nil,
        evidenceInput: XcircuiteFlowInputReference? = nil,
        topModuleName: String
    ) -> RTLVerificationFlowStageExecutor {
        RTLVerificationFlowStageExecutor(
            stageID: analysis.stageID,
            analysis: analysis,
            rtlInput: rtlInput,
            additionalRTLInputs: additionalRTLInputs,
            referenceInput: referenceInput,
            additionalReferenceInputs: additionalReferenceInputs,
            constraintsInput: constraintsInput,
            evidenceInput: evidenceInput,
            topModuleName: topModuleName
        )
    }

    public func execute(
        stage: FlowStageDefinition,
        context: FlowExecutionContext
    ) async throws -> FlowStageResult {
        do {
            try await context.checkCancellation()
            try validate(stage: stage)
            let projectRoot = try context.xcircuiteProjectRoot()
            let runDirectory = try context.xcircuiteRunDirectory()
            let resolvedRTL = try await rtlInput.resolveExisting(
                projectRoot: projectRoot,
                runDirectory: runDirectory,
                infrastructure: context.infrastructure
            )
            let rtlBinding = try await rtlInput.resolveArtifactReference(
                projectRoot: projectRoot,
                runDirectory: runDirectory,
                infrastructure: context.infrastructure,
                artifactID: "rtl-input",
                kind: ArtifactKind.rtl,
                format: format(for: resolvedRTL)
            )
            var additionalRTLBindings: [FlowArtifactBinding] = []
            additionalRTLBindings.reserveCapacity(additionalRTLInputs.count)
            for (index, input) in additionalRTLInputs.enumerated() {
                let resolvedInput = try await input.resolveExisting(
                    projectRoot: projectRoot,
                    runDirectory: runDirectory,
                    infrastructure: context.infrastructure
                )
                additionalRTLBindings.append(try await input.resolveArtifactReference(
                    projectRoot: projectRoot,
                    runDirectory: runDirectory,
                    infrastructure: context.infrastructure,
                    artifactID: "rtl-input-\(index + 1)",
                    kind: ArtifactKind.rtl,
                    format: format(for: resolvedInput)
                ))
            }
            let referenceDesign: LogicDesignReference?
            let referenceDesignBinding: FlowArtifactBinding?
            if let referenceInput {
                let resolvedReference = try await referenceInput.resolveExisting(
                    projectRoot: projectRoot,
                    runDirectory: runDirectory,
                    infrastructure: context.infrastructure
                )
                let binding = try await referenceInput.resolveArtifactReference(
                    projectRoot: projectRoot,
                    runDirectory: runDirectory,
                    infrastructure: context.infrastructure,
                    artifactID: "rtl-reference",
                    kind: ArtifactKind.rtl,
                    format: format(for: resolvedReference)
                )
                referenceDesignBinding = binding
                referenceDesign = LogicDesignReference(
                    artifact: binding.reference,
                    topDesignName: topModuleName,
                    designDigest: binding.digest.hexadecimalValue
                )
            } else {
                referenceDesign = nil
                referenceDesignBinding = nil
            }
            var additionalReferenceBindings: [FlowArtifactBinding] = []
            additionalReferenceBindings.reserveCapacity(additionalReferenceInputs.count)
            for (index, input) in additionalReferenceInputs.enumerated() {
                let resolvedInput = try await input.resolveExisting(
                    projectRoot: projectRoot,
                    runDirectory: runDirectory,
                    infrastructure: context.infrastructure
                )
                additionalReferenceBindings.append(try await input.resolveArtifactReference(
                    projectRoot: projectRoot,
                    runDirectory: runDirectory,
                    infrastructure: context.infrastructure,
                    artifactID: "rtl-reference-\(index + 1)",
                    kind: ArtifactKind.rtl,
                    format: format(for: resolvedInput)
                ))
            }
            let constraintReference: RTLConstraintReference?
            let constraintBinding: FlowArtifactBinding?
            if let constraintsInput {
                let binding = try await constraintsInput.resolveArtifactReference(
                    projectRoot: projectRoot,
                    runDirectory: runDirectory,
                    infrastructure: context.infrastructure,
                    artifactID: "rtl-constraints",
                    kind: ArtifactKind.constraint,
                    format: ArtifactFormat.sdc
                )
                constraintBinding = binding
                constraintReference = RTLConstraintReference(
                    artifact: binding.reference,
                    modeIDs: []
                )
            } else {
                constraintReference = nil
                constraintBinding = nil
            }
            let evidenceInputValue: RTLVerificationEvidenceInput?
            let evidenceBinding: FlowArtifactBinding?
            if let evidenceInput {
                let binding = try await evidenceInput.resolveArtifactReference(
                    projectRoot: projectRoot,
                    runDirectory: runDirectory,
                    infrastructure: context.infrastructure,
                    artifactID: "rtl-evidence-input",
                    kind: ArtifactKind.report,
                    format: ArtifactFormat.json
                )
                evidenceBinding = binding
                let loadedEvidence = try await loadEvidenceInput(
                    from: binding,
                    infrastructure: context.infrastructure
                )
                do {
                    try await RTLVerificationEvidenceInputArtifactAuditor().audit(
                        loadedEvidence,
                        reader: try FileSystemRTLArtifactReader(
                            projectRoot: projectRoot,
                            rootID: XcircuiteWorkspaceStore.workspaceArtifactRootID
                        )
                    )
                } catch {
                    return blockedResult(
                        code: "RTL_QUALIFICATION_ARTIFACT_INTEGRITY_FAILED",
                        message: error.localizedDescription
                    )
                }
                evidenceInputValue = loadedEvidence
            } else {
                evidenceInputValue = nil
                evidenceBinding = nil
            }
            var requestBindings = [rtlBinding] + additionalRTLBindings
            var referenceRequestBindings = additionalReferenceBindings
            if let referenceDesignBinding {
                referenceRequestBindings.insert(referenceDesignBinding, at: 0)
            }
            if let constraintBinding {
                requestBindings.append(constraintBinding)
            }
            if let evidenceBinding {
                requestBindings.append(evidenceBinding)
            }
            if let pdkInput {
                requestBindings.append(try await pdkInput.resolveArtifactReference(
                    projectRoot: projectRoot,
                    runDirectory: runDirectory,
                    infrastructure: context.infrastructure,
                    artifactID: "rtl-pdk-input",
                    kind: .technology,
                    format: .json
                ))
            }
            let uniqueImplementationBindings = uniqueFlowBindings(requestBindings)
            let uniqueReferenceBindings = uniqueFlowBindings(referenceRequestBindings)
            let uniqueRequestBindings = uniqueFlowBindings(
                uniqueImplementationBindings + uniqueReferenceBindings
            )
            let request = RTLVerificationRequest(
                runID: context.runID,
                inputBindings: try uniqueImplementationBindings.map {
                    try $0.rtlArtifactBinding()
                },
                design: LogicDesignReference(
                    artifact: rtlBinding.reference,
                    topDesignName: topModuleName,
                    designDigest: rtlBinding.digest.hexadecimalValue
                ),
                referenceDesign: referenceDesign,
                referenceInputBindings: try uniqueReferenceBindings.map {
                    try $0.rtlArtifactBinding()
                },
                constraints: constraintReference,
                analysis: analysis,
                policy: policy,
                frontend: frontend,
                proofView: proofView,
                assumptions: assumptions,
                evidenceInput: evidenceInputValue
            )
            if let blocked = await toolQualificationBlocker(request: request, context: context) {
                return blocked
            }
            if let blocked = await oracleToolQualificationBlocker(request: request, context: context) {
                return blocked
            }
            try await XcircuiteCandidateStageInputConsumer()
                .recordConsumptionIfRequired(
                    of: uniqueRequestBindings.map(\.reference),
                    stageID: stage.stageID,
                    context: context
                )
            if let resumable = try await loadResumableResult(request: request, context: context) {
                return try stageResult(
                    envelope: resumable.envelope,
                    resultArtifacts: resumable.artifacts
                )
            }
            let verificationEngine: any RTLVerificationExecuting
            if let engine {
                verificationEngine = engine
            } else {
                let environment = RTLVerificationEnvironment(
                    reader: try FileSystemRTLArtifactReader(
                        projectRoot: projectRoot,
                        rootID: XcircuiteWorkspaceStore.workspaceArtifactRootID
                    ),
                    writer: try FileSystemRTLArtifactStore(
                        artifactRoot: projectRoot,
                        namespace: RTLArtifactNamespace(validating: ".xcircuite/runs"),
                        rootID: XcircuiteWorkspaceStore.workspaceArtifactRootID
                    )
                )
                verificationEngine = RTLVerificationEngine(environment: environment)
            }
            let nativeEnvelope = try await verificationEngine.execute(request)
            try await context.checkCancellation()
            let envelope: RTLVerificationResult
            if oracleToolID != nil {
                do {
                    let oracle = try await executeOracle(
                        request: request,
                        native: nativeEnvelope,
                        context: context
                    )
                    let requestDigest = try RTLVerificationRequestDigest.make(request)
                    let builder: any RTLVerificationOracleEvidenceBuilding
                    if let oracleEvidenceBuilder {
                        builder = oracleEvidenceBuilder
                    } else {
                        builder = RTLVerificationOracleEvidenceBuilder(
                            writer: try FileSystemRTLArtifactStore(
                                artifactRoot: projectRoot,
                                namespace: RTLArtifactNamespace(validating: ".xcircuite/runs"),
                                rootID: XcircuiteWorkspaceStore.workspaceArtifactRootID
                            )
                        )
                    }
                    let evidence = try await builder.build(
                        caseID: analysis.stageID,
                        requestDigest: requestDigest,
                        native: nativeEnvelope,
                        oracle: oracle,
                        oracleProvenance: oracleProvenance(context: context),
                        runID: context.runID
                    )
                    envelope = try makeOracleEnvelope(
                        native: nativeEnvelope,
                        request: request,
                        evidence: evidence
                    )
                } catch {
                    let failedEnvelope = try makeOracleFailureEnvelope(
                        native: nativeEnvelope,
                        error: error
                    )
                    let resultArtifacts = try await persistEnvelope(
                        failedEnvelope,
                        request: request,
                        context: context
                    )
                    return try stageResult(
                        envelope: failedEnvelope,
                        resultArtifacts: resultArtifacts
                    )
                }
            } else {
                envelope = nativeEnvelope
            }
            let resultArtifacts = try await persistEnvelope(
                envelope,
                request: request,
                context: context
            )
            return try stageResult(envelope: envelope, resultArtifacts: resultArtifacts)
        } catch let cancellationError as FlowRunCancellationError {
            throw cancellationError
        } catch {
            return failureResult(code: "RTL_VERIFICATION_EXECUTION_ERROR", message: error.localizedDescription)
        }
    }

    private func validate(stage: FlowStageDefinition) throws {
        guard stage.stageID == stageID else {
            throw XcircuiteRuntimeError.stageMismatch(expected: stageID, actual: stage.stageID)
        }
        try FlowIdentifierValidator().validate(stageID, kind: .stageID)
        try FlowIdentifierValidator().validate(toolID, kind: .toolID)
        guard stageID == analysis.stageID else {
            throw XcircuiteRuntimeError.stageMismatch(expected: analysis.stageID, actual: stageID)
        }
    }

    private func toolQualificationBlocker(
        request: RTLVerificationRequest,
        context: FlowExecutionContext
    ) async -> FlowStageResult? {
        guard toolID != RTLVerificationExecutionSupport.implementationID else {
            return nil
        }
        guard let descriptor = context.toolRegistry.descriptor(toolID: toolID) else {
            return blockedResult(
                code: "RTL_TOOL_DESCRIPTOR_MISSING",
                message: "No ToolQualification descriptor is registered for \(toolID)."
            )
        }
        var requirement = RTLVerificationToolTrustPolicy().requirement(
            for: request, minimumLevel: .productionEligible)
        requirement.assessmentPolicyArtifact = descriptor.trustProfile.assessmentPolicyArtifact
        let decision = await ToolTrustEvaluator().evaluate(
            descriptor: descriptor,
            requirement: requirement,
            health: context.healthResults[toolID],
            artifactReader: context.infrastructure,
            evaluatedAt: Date()
        )
        guard decision.status == .eligible else {
            let diagnostics = decision.diagnostics.map { diagnostic in
                FlowDiagnostic(
                    severity: flowSeverity(for: diagnostic.severity),
                    code: diagnostic.code,
                    message: diagnostic.message
                )
            }
            return blockedResult(
                code: "RTL_TOOL_QUALIFICATION_REJECTED",
                message: "ToolQualification rejected \(toolID) for \(request.analysis.stageID).",
                additionalDiagnostics: diagnostics
            )
        }
        return nil
    }

    private func oracleToolQualificationBlocker(
        request: RTLVerificationRequest,
        context: FlowExecutionContext
    ) async -> FlowStageResult? {
        guard let oracleToolID else {
            return nil
        }
        if oracleToolID == toolID || oracleToolID == RTLVerificationExecutionSupport.implementationID {
            return blockedResult(
                code: "RTL_ORACLE_TOOL_NOT_INDEPENDENT",
                message: "The RTL oracle must use an implementation independent from the native or execution tool."
            )
        }
        guard let descriptor = context.toolRegistry.descriptor(toolID: oracleToolID) else {
            return blockedResult(
                code: "RTL_ORACLE_TOOL_DESCRIPTOR_MISSING",
                message: "No ToolQualification descriptor is registered for RTL oracle \(oracleToolID)."
            )
        }
        guard descriptor.kind == .rtlVerification else {
            return blockedResult(
                code: "RTL_ORACLE_TOOL_KIND_INVALID",
                message: "RTL oracle \(oracleToolID) must be registered as an RTL verification tool."
            )
        }
        guard let executablePath = descriptor.environment.executablePath,
              !executablePath
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty,
            executablePath != "in-process" else {
            return blockedResult(
                code: "RTL_ORACLE_EXECUTABLE_MISSING",
                message: "RTL oracle \(oracleToolID) must declare an executable path."
            )
        }
        var requirement = RTLVerificationToolTrustPolicy().requirement(
            for: request, minimumLevel: .oracleChecked)
        requirement.assessmentPolicyArtifact = descriptor.trustProfile.assessmentPolicyArtifact
        let decision = await ToolTrustEvaluator().evaluate(
            descriptor: descriptor,
            requirement: requirement,
            health: context.healthResults[oracleToolID],
            artifactReader: context.infrastructure,
            evaluatedAt: Date()
        )
        guard decision.status == .eligible else {
            let diagnostics = decision.diagnostics.map { diagnostic in
                FlowDiagnostic(
                    severity: flowSeverity(for: diagnostic.severity),
                    code: diagnostic.code,
                    message: diagnostic.message
                )
            }
            return blockedResult(
                code: "RTL_ORACLE_TOOL_QUALIFICATION_REJECTED",
                message: "ToolQualification rejected RTL oracle \(oracleToolID) for \(request.analysis.stageID).",
                additionalDiagnostics: diagnostics
            )
        }
        return nil
    }

    private func executeOracle(
        request: RTLVerificationRequest,
        native: RTLVerificationResult,
        context: FlowExecutionContext
    ) async throws -> RTLVerificationResult {
        if let oracleExecutor {
            return try await oracleExecutor.execute(request, native: native)
        }
        guard let oracleToolID,
              let descriptor = context.toolRegistry.descriptor(toolID: oracleToolID),
              let executablePath = descriptor.environment.executablePath else {
            throw RTLVerificationExecutionError.invalidRequest(
                "An RTL oracle tool descriptor is required when oracle execution is enabled."
            )
        }
        let resolvedExecutablePath = try XcircuiteFlowRuntimeSpec.resolvePath(
            executablePath,
            projectRoot: try context.xcircuiteProjectRoot()
        ).path(percentEncoded: false)
        let externalDescriptor = RTLExternalToolDescriptor(
            toolID: descriptor.toolID,
            executablePath: resolvedExecutablePath,
            version: descriptor.version,
            supportedAnalyses: [request.analysis],
            supportedProofViews: [request.proofView],
            limitations: descriptor.trustProfile.knownLimitations,
            timeoutSeconds: oracleTimeoutSeconds
        )
        let trustDecision = await RTLVerificationToolTrustPolicy().evaluate(
            descriptor: descriptor,
            request: request,
            health: context.healthResults[oracleToolID],
            minimumLevel: .oracleChecked,
            artifactReader: context.infrastructure
        )
        let executor = ExternalRTLVerificationOracleExecutor(
            descriptor: externalDescriptor,
            trustDecision: trustDecision,
            additionalArguments: oracleAdditionalArguments
        )
        return try await executor.execute(request, native: native)
    }

    private func oracleProvenance(context: FlowExecutionContext) -> String {
        guard let oracleToolID,
              let descriptor = context.toolRegistry.descriptor(toolID: oracleToolID) else {
            return "unregistered-rtl-oracle"
        }
        return "tool:\(descriptor.toolID)@\(descriptor.version)"
    }

    private func makeOracleEnvelope(
        native: RTLVerificationResult,
        request: RTLVerificationRequest,
        evidence: RTLVerificationOracleEvidenceBuildResult
    ) throws -> RTLVerificationResult {
        var evidenceInput = request.evidenceInput ?? RTLVerificationEvidenceInput()
        if !evidenceInput.oracleReports.contains(evidence.evidence.report) {
            evidenceInput.oracleReports.append(evidence.evidence.report)
        }
        if !evidenceInput.oracleEvidence.contains(evidence.evidence) {
            evidenceInput.oracleEvidence.append(evidence.evidence)
        }
        let requestDigest = try RTLVerificationRequestDigest.make(request)
        let assessment = RTLVerificationEvidenceEvaluator().evaluate(
            implementationID: native.payload.record.implementationID,
            implementationVersion: native.payload.record.implementationVersion,
            corpusEvaluations: evidenceInput.corpusEvaluations,
            oracleReports: evidenceInput.oracleReports,
            oracleEvidence: evidenceInput.oracleEvidence,
            expectedRequestDigest: requestDigest,
            checkedAt: Date()
        )
        var payload = native.payload
        payload.record = assessment
        var diagnostics = native.rtlDiagnostics
        let correlationPassed = evidence.evidence.report.matched
            && evidence.evidence.report.independenceVerified
        if !correlationPassed {
            diagnostics.append(RTLDiagnostic(
                severity: .error,
                code: "RTL_ORACLE_CORRELATION_FAILED",
                message: "The independent RTL oracle did not match the native verification result.",
                suggestedActions: ["inspect_oracle_evidence", "fix_backend_divergence", "rerun_qualified_oracle"]
            ))
        }
        let status = correlationPassed
            ? RTLVerificationExecutionSupport.status(
                requested: native.status,
                findings: payload.findings,
                coverage: payload.coverage,
                policy: request.policy,
                proofStatus: payload.proofStatus,
                proofEvidenceKind: payload.proofEvidenceKind,
                proofView: payload.proofView,
                assessment: assessment
            )
            : .blocked
        return try RTLVerificationResult(
            schemaVersion: native.schemaVersion,
            runID: native.runID,
            status: status,
            diagnostics: diagnostics,
            artifactBindings: uniqueRTLArtifactBindings(
                native.artifactBindings + [
                    evidence.nativeArtifact,
                    evidence.oracleArtifact,
                    evidence.evidenceArtifact,
                ]
            ),
            provenance: native.provenance,
            payload: payload
        )
    }

    private func makeOracleFailureEnvelope(
        native: RTLVerificationResult,
        error: Error
    ) throws -> RTLVerificationResult {
        var diagnostics = native.rtlDiagnostics
        diagnostics.append(RTLDiagnostic(
            severity: .error,
            code: "RTL_ORACLE_CORRELATION_EXECUTION_FAILED",
            message: error.localizedDescription,
            suggestedActions: ["inspect_external_tool_log", "verify_oracle_artifacts", "retry_run"]
        ))
        return try RTLVerificationResult(
            schemaVersion: native.schemaVersion,
            runID: native.runID,
            status: .blocked,
            diagnostics: diagnostics,
            artifactBindings: native.artifactBindings,
            provenance: native.provenance,
            payload: native.payload
        )
    }

    private func uniqueRTLArtifactBindings(
        _ bindings: [RTLArtifactBinding]
    ) -> [RTLArtifactBinding] {
        var identities = Set<ArtifactID>()
        var unique: [RTLArtifactBinding] = []
        unique.reserveCapacity(bindings.count)
        for binding in bindings {
            if identities.insert(binding.reference.id).inserted {
                unique.append(binding)
            }
        }
        return unique
    }

    private func uniqueFlowBindings(
        _ bindings: [FlowArtifactBinding]
    ) -> [FlowArtifactBinding] {
        var identities = Set<ArtifactID>()
        var unique: [FlowArtifactBinding] = []
        unique.reserveCapacity(bindings.count)
        for binding in bindings {
            if identities.insert(binding.reference.id).inserted {
                unique.append(binding)
            }
        }
        return unique
    }

    private func blockedResult(
        code: String,
        message: String,
        additionalDiagnostics: [FlowDiagnostic] = []
    ) -> FlowStageResult {
        let diagnostic = FlowDiagnostic(severity: .error, code: code, message: message)
        let diagnostics = [diagnostic] + additionalDiagnostics
        return FlowStageResult(
            stageID: stageID,
            status: .blocked,
            diagnostics: diagnostics,
            gates: [FlowGateResult(gateID: stageID, status: .blocked, diagnostics: diagnostics)]
        )
    }

    private func flowSeverity(for severity: ToolDiagnosticSeverity) -> FlowDiagnosticSeverity {
        switch severity {
        case .info:
            return .info
        case .warning:
            return .warning
        case .error:
            return .error
        }
    }

    private func persistEnvelope(
        _ envelope: RTLVerificationResult,
        request: RTLVerificationRequest,
        context: FlowExecutionContext
    ) async throws -> [FlowArtifactBinding] {
        try validateProofClassification(envelope)
        let requestReference = try await context.persistJSONArtifact(
            request,
            artifactID: "rtl-verification-request",
            stageID: stageID,
            fileName: "rtl-verification-request.json",
            role: .input,
            kind: .request,
            mode: .immutable
        )
        let resultReference = try await context.persistJSONArtifact(
            envelope,
            artifactID: "rtl-verification-result",
            stageID: stageID,
            fileName: "rtl-verification-result.json",
            kind: ArtifactKind.report,
            producer: envelope.provenance.producer,
            mode: .replaceable
        )
        let assessmentReference = try await context.persistJSONArtifact(
            envelope.payload.record,
            artifactID: "rtl-verification-evidence-assessment",
            stageID: stageID,
            fileName: "evidence-assessment.json",
            kind: ArtifactKind.report,
            mode: .replaceable
        )
        let requestDigest = try digest(for: request)
        let auditArtifactIDs = envelope.artifactBindings.map(\.logicalID)
            + [
                "rtl-verification-result",
                "rtl-verification-evidence-assessment",
                "rtl-verification-audit"
            ]
        let auditRecord = RTLVerificationStageAuditRecord(
            stageID: stageID,
            runID: context.runID,
            requestDigest: requestDigest,
            status: envelope.status,
            evidenceMaturity: envelope.payload.record.maturity,
            artifactIDs: auditArtifactIDs,
            resumable: envelope.status == .completed || envelope.status == .blocked,
            nextActions: suggestedActions(for: envelope)
        )
        let auditReference = try await context.persistJSONArtifact(
            auditRecord,
            artifactID: "rtl-verification-audit",
            stageID: stageID,
            directory: "audit",
            fileName: "rtl-verification-audit.json",
            kind: ArtifactKind.report,
            mode: .replaceable
        )
        return [requestReference, resultReference, assessmentReference, auditReference]
    }

    private func loadEvidenceInput(
        from binding: FlowArtifactBinding,
        infrastructure: any FlowRunInfrastructure
    ) async throws -> RTLVerificationEvidenceInput {
        let data: Data
        do {
            data = try await infrastructure.loadArtifactContent(for: binding)
        } catch {
            throw RTLVerificationExecutionError.invalidArtifact(
                "Could not read RTL evidence input \(binding.availabilityDescription): \(error.localizedDescription)"
            )
        }
        do {
            return try JSONDecoder().decode(RTLVerificationEvidenceInput.self, from: data)
        } catch {
            throw RTLVerificationExecutionError.invalidArtifact(
                "Could not decode RTL evidence input \(binding.availabilityDescription): \(error.localizedDescription)"
            )
        }
    }

    private func loadResumableResult(
        request: RTLVerificationRequest,
        context: FlowExecutionContext
    ) async throws -> (envelope: RTLVerificationResult, artifacts: [FlowArtifactBinding])? {
        let definitions = try persistedArtifactDefinitions(context: context)
        let ledger = try await context.infrastructure.loadRunLedger(runID: context.runID)
        var contents: [String: Data] = [:]
        var bindings: [FlowArtifactBinding] = []
        bindings.reserveCapacity(definitions.count)
        for definition in definitions {
            let matches = ledger.artifacts.filter { binding in
                binding.logicalID == definition.logicalID
                    && binding.descriptor == definition.descriptor
                    && binding.availability == .local(
                        artifactID: binding.reference.id,
                        rootID: XcircuiteWorkspaceStore.workspaceArtifactRootID,
                        relativePath: definition.relativePath
                    )
            }
            guard !matches.isEmpty else {
                return nil
            }
            guard matches.count == 1, let binding = matches.first else {
                throw RTLVerificationExecutionError.invalidArtifact(
                    "Multiple persisted RTL artifacts match \(definition.logicalID) at \(definition.relativePath.stringValue)."
                )
            }
            let data = try await context.infrastructure.loadArtifactContent(for: binding)
            contents[definition.logicalID] = data
            bindings.append(binding)
        }
        guard let auditData = contents["rtl-verification-audit"],
              let resultData = contents["rtl-verification-result"],
              let requestData = contents["rtl-verification-request"],
              let assessmentData = contents["rtl-verification-evidence-assessment"] else {
            return nil
        }
        guard try JSONDecoder().decode(RTLVerificationRequest.self, from: requestData) == request else {
            throw RTLVerificationExecutionError.invalidArtifact(
                "The persisted RTL verification request does not match the resumed request."
            )
        }
        let audit = try JSONDecoder().decode(RTLVerificationStageAuditRecord.self, from: auditData)
        guard audit.stageID == stageID,
              audit.runID == context.runID,
              audit.resumable,
              audit.status == .completed || audit.status == .blocked,
              audit.artifactIDs.contains("rtl-verification-result"),
              audit.artifactIDs.contains("rtl-verification-evidence-assessment"),
              audit.artifactIDs.contains("rtl-verification-audit"),
              audit.requestDigest == (try digest(for: request)) else {
            return nil
        }
        let envelope = try JSONDecoder().decode(RTLVerificationResult.self, from: resultData)
        guard envelope.runID == context.runID, envelope.status == audit.status else {
            return nil
        }
        if oracleToolID != nil,
           !envelope.artifactBindings.contains(where: { binding in
               binding.logicalID == "oracle-\(stageID)-evidence"
           }) {
            return nil
        }
        let assessment = try JSONDecoder().decode(RTLVerificationEvidenceAssessment.self, from: assessmentData)
        guard assessment == envelope.payload.record,
              audit.evidenceMaturity == envelope.payload.record.maturity else {
            throw RTLVerificationExecutionError.invalidArtifact(
                "The persisted RTL evidence assessment does not match the result envelope."
            )
        }
        return (
            envelope: envelope,
            artifacts: bindings
        )
    }

    private struct PersistedArtifactDefinition {
        var logicalID: String
        var relativePath: ArtifactRelativePath
        var descriptor: ArtifactDescriptor
    }

    private func persistedArtifactDefinitions(
        context: FlowExecutionContext
    ) throws -> [PersistedArtifactDefinition] {
        let definitions: [(String, String, String)] = [
            ("raw", "rtl-verification-request.json", "rtl-verification-request"),
            ("raw", "rtl-verification-result.json", "rtl-verification-result"),
            ("raw", "evidence-assessment.json", "rtl-verification-evidence-assessment"),
            ("audit", "rtl-verification-audit.json", "rtl-verification-audit")
        ]
        return try definitions.map { directory, fileName, artifactID in
            PersistedArtifactDefinition(
                logicalID: artifactID,
                relativePath: try ArtifactRelativePath(
                    segments: ".xcircuite/runs/\(context.runID)/stages/\(stageID)/\(directory)/\(fileName)"
                        .split(separator: "/")
                        .map(String.init)
                ),
                descriptor: ArtifactDescriptor(
                    role: artifactID == "rtl-verification-request" ? .input : .output,
                    kind: artifactID == "rtl-verification-request" ? .request : .report,
                    format: ArtifactFormat.json
                )
            )
        }
    }

    private func suggestedActions(
        for envelope: RTLVerificationResult
    ) -> [String] {
        let findingActions = envelope.payload.findings.flatMap(\.suggestedActions)
        let diagnosticActions = envelope.rtlDiagnostics.flatMap(\.suggestedActions)
        return Array(Set(findingActions + diagnosticActions)).sorted()
    }

    private func digest(for request: RTLVerificationRequest) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try SHA256ContentDigester()
            .digest(data: try encoder.encode(request))
            .hexadecimalValue
    }

    private func stageResult(
        envelope: RTLVerificationResult,
        resultArtifacts: [FlowArtifactBinding]
    ) throws -> FlowStageResult {
        try validateProofClassification(envelope)
        let diagnostics = envelope.rtlDiagnostics.map(flowDiagnostic)
        let gate = FlowGateResult(
            gateID: stageID,
            status: gateStatus(for: envelope.status),
            diagnostics: diagnostics
        )
        let stageStatus: FlowStageStatus
        switch envelope.status {
        case .completed: stageStatus = .succeeded
        case .blocked: stageStatus = .blocked
        case .failed, .cancelled: stageStatus = .failed
        }
        return FlowStageResult(
            stageID: stageID,
            status: stageStatus,
            diagnostics: diagnostics,
            gates: [gate],
            artifacts: uniqueFlowBindings(
                try envelope.artifactBindings.map { try $0.flowArtifactBinding() }
                    + resultArtifacts
            )
        )
    }

    private func failureResult(code: String, message: String) -> FlowStageResult {
        let diagnostic = FlowDiagnostic(severity: .error, code: code, message: message)
        return FlowStageResult(
            stageID: stageID,
            status: .failed,
            diagnostics: [diagnostic],
            gates: [FlowGateResult(gateID: stageID, status: .failed, diagnostics: [diagnostic])]
        )
    }

    private func validateProofClassification(_ result: RTLVerificationResult) throws {
        if result.payload.proofEvidenceKind == .structuralComparison
            || result.payload.proofEvidenceKind == .boundedTrace
            || !result.payload.proofView.requiresSolver {
            guard result.payload.proofArtifactIDs.isEmpty,
                  result.payload.proofStatus != "proved" else {
                throw RTLVerificationExecutionError.invalidArtifact(
                    "Structural comparison and bounded traces cannot supply functional proof artifact IDs or a proved verdict."
                )
            }
        }
    }

    private func flowDiagnostic(_ diagnostic: RTLDiagnostic) -> FlowDiagnostic {
        let severity: FlowDiagnosticSeverity
        switch diagnostic.severity {
        case .info: severity = .info
        case .warning: severity = .warning
        case .error: severity = .error
        }
        return FlowDiagnostic(severity: severity, code: diagnostic.code, message: diagnostic.message)
    }

    private func gateStatus(for status: RTLExecutionStatus) -> FlowGateStatus {
        switch status {
        case .completed: return .passed
        case .failed: return .failed
        case .blocked: return .blocked
        case .cancelled: return .incomplete
        }
    }

    private func format(for url: URL) -> ArtifactFormat {
        switch url.pathExtension.lowercased() {
        case "sv", "svh": return .systemVerilog
        case "v", "vh": return .verilog
        case "sdc": return .sdc
        case "json": return .json
        default: return .text
        }
    }
}
