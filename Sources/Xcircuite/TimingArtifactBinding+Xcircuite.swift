import CircuiteFoundation
import CircuiteFoundationFoundation
import DesignFlowKernel
import TimingCore

extension FlowArtifactBinding {
    func timingArtifactBinding() throws -> TimingArtifactBinding {
        let timingAvailability: ArtifactAvailability
        switch availability {
        case .local(let artifactID, _, let relativePath):
            timingAvailability = .local(
                artifactID: artifactID,
                rootID: try ArtifactRootID(
                    rawValue: TimingArtifactBinding.workspaceRootIdentifier
                ),
                relativePath: relativePath
            )
        case .service:
            timingAvailability = availability
        }
        return try TimingArtifactBinding(
            reference: reference,
            availability: timingAvailability
        )
    }
}

extension TimingArtifactBinding {
    func flowArtifactBinding(
        logicalID: String,
        producer: ProducerIdentity?
    ) throws -> FlowArtifactBinding {
        guard case .local(let artifactID, let rootID, let relativePath) = availability,
              rootID.rawValue == TimingArtifactBinding.workspaceRootIdentifier else {
            throw XcircuiteRuntimeError.invalidInputReference(
                "Timing output artifact must use a project-relative materialization."
            )
        }
        return try FlowArtifactBinding(
            logicalID: logicalID,
            reference: reference,
            availability: .local(
                artifactID: artifactID,
                rootID: ArtifactRootID(rawValue: "xcircuite-project"),
                relativePath: relativePath
            ),
            producer: producer
        )
    }
}
