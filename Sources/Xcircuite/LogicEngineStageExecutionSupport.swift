import DesignFlowKernel
import CircuiteFoundation
import Foundation
import LogicEngineCore
import LogicIR
import LogicDesignSerialization
import RTLVerificationCore

struct LogicEngineStageExecutionSupport: Sendable {
    private let artifactBuilder: StageArtifactReferenceBuilder

    init(artifactBuilder: StageArtifactReferenceBuilder = StageArtifactReferenceBuilder()) {
        self.artifactBuilder = artifactBuilder
    }

    func persistResult<Value: Encodable>(
        _ result: Value,
        fileName: String,
        artifactID: String,
        stageID: String,
        context: FlowExecutionContext,
        producer: ProducerIdentity? = nil,
        mode: FlowArtifactPersistenceMode = .replaceable
    ) async throws -> FlowArtifactBinding {
        try await context.persistJSONArtifact(
            result,
            artifactID: artifactID,
            stageID: stageID,
            fileName: fileName,
            kind: .report,
            producer: producer,
            mode: mode
        )
    }

    func result(
        status: LogicExecutionStatus,
        diagnostics: [DesignDiagnostic],
        artifacts: [FlowArtifactBinding],
        resultArtifact: FlowArtifactBinding,
        stageID: String,
        gateID: String,
        context: FlowExecutionContext
    ) throws -> FlowStageResult {
        let flowDiagnostics = diagnostics.map(Self.flowDiagnostic)
        let integrityGate = StageArtifactIntegrityGateBuilder().gate(
            for: artifacts + [resultArtifact],
            projectRoot: try context.xcircuiteProjectRoot()
        )
        let gateStatus: FlowGateStatus
        let stageStatus: FlowStageStatus
        switch status {
        case .completed:
            gateStatus = integrityGate.status == .passed ? .passed : .failed
            stageStatus = integrityGate.status == .passed ? .succeeded : .failed
        case .failed:
            gateStatus = .failed
            stageStatus = .failed
        case .blocked:
            gateStatus = .blocked
            stageStatus = .blocked
        case .cancelled:
            gateStatus = .incomplete
            stageStatus = .failed
        }
        return FlowStageResult(
            stageID: stageID,
            status: stageStatus,
            diagnostics: flowDiagnostics + integrityGate.diagnostics,
            gates: [
                FlowGateResult(gateID: gateID, status: gateStatus, diagnostics: flowDiagnostics),
                integrityGate,
            ],
            artifacts: artifacts + [resultArtifact]
        )
    }

    func rtlResult(
        _ result: RTLVerificationResult,
        resultArtifact: FlowArtifactBinding,
        stageID: String,
        gateID: String,
        context: FlowExecutionContext,
        additionalArtifacts: [FlowArtifactBinding] = [],
        additionalDiagnostics: [DesignDiagnostic] = [],
        stageStatusOverride: FlowStageStatus? = nil,
        gateStatusOverride: FlowGateStatus? = nil
    ) throws -> FlowStageResult {
        let diagnostics = result.rtlDiagnostics.map { diagnostic in
            let severity: FlowDiagnosticSeverity
            switch diagnostic.severity {
            case .info: severity = .info
            case .warning: severity = .warning
            case .error: severity = .error
            }
            return FlowDiagnostic(severity: severity, code: diagnostic.code, message: diagnostic.message)
        } + additionalDiagnostics.map(Self.flowDiagnostic)
        let artifacts = try result.artifactBindings.enumerated().map { index, binding in
            return try binding.flowArtifactBinding(
                producer: result.provenance.producer,
                fallbackLogicalID: "\(stageID)-rtl-artifact-\(index + 1)"
            )
        } + [resultArtifact] + additionalArtifacts
        let integrityGate = StageArtifactIntegrityGateBuilder().gate(
            for: artifacts,
            projectRoot: try context.xcircuiteProjectRoot()
        )
        let gateStatus: FlowGateStatus
        let stageStatus: FlowStageStatus
        switch result.status {
        case .completed:
            gateStatus = integrityGate.status == .passed ? .passed : .failed
            stageStatus = integrityGate.status == .passed ? .succeeded : .failed
        case .failed:
            gateStatus = .failed
            stageStatus = .failed
        case .blocked:
            gateStatus = .blocked
            stageStatus = .blocked
        case .cancelled:
            gateStatus = .incomplete
            stageStatus = .failed
        }
        return FlowStageResult(
            stageID: stageID,
            status: stageStatusOverride ?? stageStatus,
            diagnostics: diagnostics + integrityGate.diagnostics,
            gates: [
                FlowGateResult(gateID: gateID, status: gateStatusOverride ?? gateStatus, diagnostics: diagnostics),
                integrityGate,
            ],
            artifacts: artifacts
        )
    }

    func logicArtifactBindings(
        _ bindings: [LogicArtifactBinding],
        logicalIDsByReference: [ArtifactReference: String],
        producer: ProducerIdentity,
        context: FlowExecutionContext
    ) throws -> [FlowArtifactBinding] {
        let returnedReferences = Set(bindings.map(\.reference))
        for (reference, logicalID) in logicalIDsByReference where !returnedReferences.contains(reference) {
            throw LogicArtifactFlowBindingError.staleLogicalIDProjection(logicalID: logicalID)
        }
        let projectedLogicalIDs = logicalIDsByReference.values
        guard Set(projectedLogicalIDs).count == projectedLogicalIDs.count else {
            let duplicate = Dictionary(grouping: projectedLogicalIDs, by: { $0 })
                .first(where: { $0.value.count > 1 })?.key ?? "unknown"
            throw LogicArtifactFlowBindingError.duplicateLogicalID(duplicate)
        }
        let projectRoot = try context.xcircuiteProjectRoot()
        return try bindings.map { binding in
            guard let logicalID = logicalIDsByReference[binding.reference] else {
                throw LogicArtifactFlowBindingError.missingLogicalID(
                    artifactID: binding.reference.id.description
                )
            }
            return try binding.flowArtifactBinding(
                logicalID: logicalID,
                producer: producer,
                projectRoot: projectRoot
            )
        }
    }

    func failure(
        stageID: String,
        gateID: String,
        code: String,
        message: String
    ) -> FlowStageResult {
        let diagnostic = FlowDiagnostic(severity: .error, code: code, message: message)
        return FlowStageResult(
            stageID: stageID,
            status: .failed,
            diagnostics: [diagnostic],
            gates: [FlowGateResult(gateID: gateID, status: .failed, diagnostics: [diagnostic])]
        )
    }

    func blocked(
        stageID: String,
        gateID: String,
        code: String,
        message: String
    ) -> FlowStageResult {
        let diagnostic = FlowDiagnostic(severity: .error, code: code, message: message)
        return FlowStageResult(
            stageID: stageID,
            status: .blocked,
            diagnostics: [diagnostic],
            gates: [FlowGateResult(gateID: gateID, status: .blocked, diagnostics: [diagnostic])]
        )
    }

    func validate(stage: FlowStageDefinition, stageID: String, toolID: String) throws {
        guard stage.stageID == stageID else {
            throw XcircuiteRuntimeError.stageMismatch(expected: stageID, actual: stage.stageID)
        }
        try FlowIdentifierValidator().validate(stageID, kind: .stageID)
        try FlowIdentifierValidator().validate(toolID, kind: .toolID)
    }

    private static func flowDiagnostic(_ diagnostic: DesignDiagnostic) -> FlowDiagnostic {
        let severity: FlowDiagnosticSeverity
        switch diagnostic.severity {
        case .information: severity = .info
        case .warning: severity = .warning
        case .error: severity = .error
        }
        let detail = diagnostic.detail.map { value in " (\(value))" } ?? ""
        return FlowDiagnostic(
            severity: severity,
            code: diagnostic.code.rawValue,
            message: diagnostic.summary + detail
        )
    }
}
