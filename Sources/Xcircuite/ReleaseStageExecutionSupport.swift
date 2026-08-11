import DFTCore
import DesignFlowKernel
import CircuiteFoundation
import Foundation
import ReleaseCore
import ReleaseEngine
import SignoffEngine
import TapeoutEngine

protocol ReleaseStageExecutionResult: Sendable {
    var status: ReleaseExecutionStatus { get }
    var diagnostics: [DesignDiagnostic] { get }
}

extension SignoffResult: ReleaseStageExecutionResult {}
extension TapeoutResult: ReleaseStageExecutionResult {}

struct ReleaseStageExecutionSupport: Sendable {
    func persistResult<Result: Encodable>(
        _ result: Result,
        stageID: String,
        artifactID: String,
        context: FlowExecutionContext,
        producer: ProducerIdentity? = nil,
        mode: FlowArtifactPersistenceMode = .replaceable
    ) async throws -> FlowArtifactBinding {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try await context.persistArtifact(
            encoder.encode(result),
            artifactID: artifactID,
            stageID: stageID,
            fileName: "result.json",
            kind: ArtifactKind.report,
            format: ArtifactFormat.json,
            producer: producer,
            mode: mode
        )
    }

    func persistRequest(
        _ data: Data,
        stageID: String,
        artifactID: String,
        context: FlowExecutionContext
    ) async throws -> FlowArtifactBinding {
        return try await context.persistArtifact(
            data,
            artifactID: artifactID,
            stageID: stageID,
            fileName: "request.json",
            role: .input,
            kind: .request,
            format: .json,
            mode: .immutable
        )
    }

    func encodeRequest<Value: Encodable>(_ value: Value) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(value)
    }

    func provenance(
        _ provenance: ExecutionProvenance,
        retaining input: FlowArtifactBinding
    ) throws -> ExecutionProvenance {
        var inputs = provenance.inputs
        if !inputs.contains(input.reference) {
            inputs.append(input.reference)
        }
        return try ExecutionProvenance(
            producer: provenance.producer,
            supportingTools: provenance.supportingTools,
            inputs: inputs.sorted { $0.id.description < $1.id.description },
            invocation: provenance.invocation,
            environment: provenance.environment,
            configurationDigest: provenance.configurationDigest,
            inputDesignRevision: provenance.inputDesignRevision,
            outputDesignRevision: provenance.outputDesignRevision,
            randomSeed: provenance.randomSeed,
            startedAt: provenance.startedAt,
            completedAt: provenance.completedAt
        )
    }

    func stageResult<Result: ReleaseStageExecutionResult>(
        result: Result,
        stageID: String,
        artifacts: [FlowArtifactBinding],
        approved: Bool
    ) -> FlowStageResult {
        let diagnostics = result.diagnostics.map(flowDiagnostic)
        let gateStatus: FlowGateStatus
        let stageStatus: FlowStageStatus
        switch result.status {
        case .completed:
            gateStatus = approved ? .passed : .failed
            stageStatus = approved ? .succeeded : .failed
        case .blocked:
            gateStatus = .blocked
            stageStatus = .blocked
        case .failed:
            gateStatus = .failed
            stageStatus = .failed
        case .cancelled:
            gateStatus = .incomplete
            stageStatus = .failed
        }
        return FlowStageResult(
            stageID: stageID,
            status: stageStatus,
            diagnostics: diagnostics,
            gates: [FlowGateResult(gateID: stageID, status: gateStatus, diagnostics: diagnostics)],
            artifacts: uniqueArtifacts(artifacts)
        )
    }

    func validate(stage: FlowStageDefinition, stageID: String, toolID: String) throws {
        guard stage.stageID == stageID else {
            throw XcircuiteRuntimeError.stageMismatch(expected: stageID, actual: stage.stageID)
        }
        try FlowIdentifierValidator().validate(stageID, kind: .stageID)
        try FlowIdentifierValidator().validate(toolID, kind: .toolID)
    }

    func failureResult(stageID: String, code: String, message: String) -> FlowStageResult {
        let diagnostic = FlowDiagnostic(severity: .error, code: code, message: message)
        return FlowStageResult(
            stageID: stageID,
            status: .failed,
            diagnostics: [diagnostic],
            gates: [FlowGateResult(gateID: stageID, status: .failed, diagnostics: [diagnostic])]
        )
    }

    private func flowDiagnostic(_ diagnostic: DesignDiagnostic) -> FlowDiagnostic {
        let severity: FlowDiagnosticSeverity
        switch diagnostic.severity {
        case .information:
            severity = .info
        case .warning:
            severity = .warning
        case .error:
            severity = .error
        }
        return FlowDiagnostic(
            severity: severity,
            code: diagnostic.code.rawValue,
            message: diagnostic.summary
        )
    }

    private func uniqueArtifacts(_ artifacts: [FlowArtifactBinding]) -> [FlowArtifactBinding] {
        Array(Set(artifacts)).sorted(by: {
            if $0.logicalID != $1.logicalID {
                return $0.logicalID < $1.logicalID
            }
            return $0.reference.id.description < $1.reference.id.description
        })
    }
}
