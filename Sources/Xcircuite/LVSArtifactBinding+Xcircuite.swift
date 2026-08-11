import DesignFlowKernel
import Foundation
import LVSEngine

extension FlowArtifactBinding {
    func lvsArtifactBinding(relativeTo projectRoot: URL) throws -> LVSArtifactBinding {
        try LVSArtifactBinding.local(
            logicalID: logicalID,
            reference: reference,
            fileURL: localLocator().location.resolvedFileURL(relativeTo: projectRoot),
            producer: producer
        )
    }
}
