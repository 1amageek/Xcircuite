import CircuiteFoundation
import DesignFlowKernel
import ElectricalSignoffCore

extension ElectricalArtifactBinding {
    func flowArtifactBinding(
        producer: ProducerIdentity? = nil
    ) throws -> FlowArtifactBinding {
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
