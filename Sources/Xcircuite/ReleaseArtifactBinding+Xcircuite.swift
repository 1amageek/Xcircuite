import CircuiteFoundation
import DesignFlowKernel
import ReleaseCore

extension ReleaseArtifactBinding {
    func flowBinding(producer: ProducerIdentity? = nil) throws -> FlowArtifactBinding {
        try FlowArtifactBinding(
            logicalID: logicalID,
            reference: reference,
            availability: availability,
            producer: producer
        )
    }
}

extension FlowArtifactBinding {
    func releaseBinding() throws -> ReleaseArtifactBinding {
        try ReleaseArtifactBinding(
            logicalID: logicalID,
            reference: reference,
            availability: availability
        )
    }
}
