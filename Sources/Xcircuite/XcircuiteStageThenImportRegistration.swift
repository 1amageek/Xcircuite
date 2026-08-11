import CircuiteFoundation
import DesignFlowKernel
import Foundation

public struct XcircuiteStageThenImportRegistration: Sendable {
    public let registration: XcircuiteOperationRegistration
    public let spec: XcircuiteFlowStageExecutorSpec
    public let inputSchemaID: String
    public let targetFacetIDs: Set<DesignFacetID>
    public let requiredVerification: [XcircuiteVerificationRequirement]
    public let importPlanner: any XcircuiteDesignImportPlanning
    public let proposer: any XcircuiteCandidateActionProposalMaking

    public init(
        domainID: String,
        handlerVersion: String,
        handlerIdentity: String,
        spec: XcircuiteFlowStageExecutorSpec,
        inputSchemaID: String,
        targetFacetIDs: Set<DesignFacetID>,
        requiredVerification: [XcircuiteVerificationRequirement],
        importPlanner: any XcircuiteDesignImportPlanning,
        proposer: any XcircuiteCandidateActionProposalMaking
    ) {
        self.registration = XcircuiteOperationRegistration(
            key: XcircuiteOperationKey(
                domainID: domainID,
                operationID: spec.stageID
            ),
            kind: .stageThenImport,
            handlerVersion: handlerVersion,
            handlerIdentity: handlerIdentity
        )
        self.spec = spec
        self.inputSchemaID = inputSchemaID
        self.targetFacetIDs = targetFacetIDs
        self.requiredVerification = requiredVerification
        self.importPlanner = importPlanner
        self.proposer = proposer
    }

    public func makeExecutor(
        projectRoot: URL,
        toolchainProfile: XcircuiteFlowToolchainProfile? = nil
    ) throws -> any FlowStageExecutor {
        try spec.makeExecutor(
            projectRoot: projectRoot,
            toolchainProfile: toolchainProfile
        )
    }
}
