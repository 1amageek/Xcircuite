import CircuiteFoundation
import DesignFlowKernel
import Foundation

public struct XcircuitePreparedArtifact: Sendable, Hashable {
    public let binding: FlowArtifactBinding
    public let content: Data

    public init(binding: FlowArtifactBinding, content: Data) {
        self.binding = binding
        self.content = content
    }

    public var reference: ArtifactReference { binding.reference }
}
