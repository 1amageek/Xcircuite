import DesignFlowKernel

public protocol XcircuiteFlowRunning: Sendable {
    var operationRegistry: XcircuiteOperationRegistry { get }

    func run(request: FlowOperationRequest) async throws -> FlowRunResult
}

extension XcircuiteFlowRuntime: XcircuiteFlowRunning {}
