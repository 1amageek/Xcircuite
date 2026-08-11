import CircuiteFoundation
import DesignFlowKernel
import PhysicalDesignCore

extension PhysicalDesignArtifactBinding {
    init(flowBinding: FlowArtifactBinding) throws {
        try self.init(
            logicalID: flowBinding.logicalID,
            reference: flowBinding.reference,
            availability: flowBinding.availability
        )
    }

    func flowBinding(producer: ProducerIdentity? = nil) throws -> FlowArtifactBinding {
        let flowAvailability: ArtifactAvailability
        switch availability {
        case .local(let artifactID, _, let relativePath):
            flowAvailability = .local(
                artifactID: artifactID,
                rootID: XcircuiteWorkspaceStore.workspaceArtifactRootID,
                relativePath: relativePath
            )
        case .service:
            flowAvailability = availability
        }
        return try FlowArtifactBinding(
            logicalID: logicalID,
            reference: reference,
            availability: flowAvailability,
            producer: producer
        )
    }
}
