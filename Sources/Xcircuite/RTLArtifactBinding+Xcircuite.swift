import CircuiteFoundation
import DesignFlowKernel
import RTLVerificationCore

extension FlowArtifactBinding {
    func rtlArtifactBinding() throws -> RTLArtifactBinding {
        try RTLArtifactBinding(
            logicalID: logicalID,
            reference: reference,
            availability: availability
        )
    }
}

extension RTLArtifactBinding {
    func flowArtifactBinding(
        producer: ProducerIdentity? = nil,
        fallbackLogicalID: String? = nil
    ) throws -> FlowArtifactBinding {
        try FlowArtifactBinding(
            logicalID: fallbackLogicalID ?? logicalID,
            reference: reference,
            availability: availability,
            producer: producer
        )
    }
}
