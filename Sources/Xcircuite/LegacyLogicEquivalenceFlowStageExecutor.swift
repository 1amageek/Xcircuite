import DesignFlowKernel
import RTLVerificationCore

/// Retained compatibility entry point for a retired structural comparison profile.
@available(*, deprecated, message: "Use LogicEquivalenceFlowStageExecutor with a v3 checked actual-cell receipt request.")
public struct LegacyLogicEquivalenceFlowStageExecutor: FlowStageExecutor {
    public let stageID: String
    public let toolID: String

    public init(stageID: String = "logic.equivalence", toolID: String = "native-rtl-verification",
                requestInput: XcircuiteFlowInputReference, engine: (any RTLVerificationExecuting)? = nil) {
        self.stageID = stageID; self.toolID = toolID
    }

    public func execute(stage: FlowStageDefinition, context: FlowExecutionContext) async throws -> FlowStageResult {
        try await context.checkCancellation()
        let support = LogicEngineStageExecutionSupport()
        try support.validate(stage: stage, stageID: stageID, toolID: toolID)
        return support.blocked(stageID: stageID, gateID: stageID, code: "LOGIC_LEGACY_EQUIVALENCE_UNSUPPORTED",
            message: "Retired structural evidence cannot establish actual-cell functional equivalence. Use the v3 receipt replay stage.")
    }
}
