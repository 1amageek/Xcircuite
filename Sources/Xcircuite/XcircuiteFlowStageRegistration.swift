import DesignFlowKernel
import Foundation

public struct XcircuiteFlowStageRegistration: Sendable, Hashable {
    public let registration: XcircuiteOperationRegistration
    public let spec: XcircuiteFlowStageExecutorSpec

    public init(
        domainID: String,
        handlerVersion: String,
        handlerIdentity: String,
        spec: XcircuiteFlowStageExecutorSpec
    ) {
        self.registration = XcircuiteOperationRegistration(
            key: XcircuiteOperationKey(
                domainID: domainID,
                operationID: spec.stageID
            ),
            kind: .stage,
            handlerVersion: handlerVersion,
            handlerIdentity: handlerIdentity
        )
        self.spec = spec
    }

    public init(
        spec: XcircuiteFlowStageExecutorSpec,
        handlerVersion: String = "flow-runtime-schema-8"
    ) {
        self.init(
            domainID: spec.operationDomainID,
            handlerVersion: handlerVersion,
            handlerIdentity: spec.operationHandlerIdentity,
            spec: spec
        )
    }

    public func makeExecutor(
        projectRoot: URL,
        toolchainProfile: XcircuiteFlowToolchainProfile? = nil,
        workspaceSession: XcircuiteWorkspaceSession? = nil
    ) throws -> any FlowStageExecutor {
        try spec.makeExecutor(
            projectRoot: projectRoot,
            toolchainProfile: toolchainProfile,
            workspaceSession: workspaceSession
        )
    }
}
