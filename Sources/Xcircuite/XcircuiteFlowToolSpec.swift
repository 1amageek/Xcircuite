import CircuiteFoundation
import DesignFlowKernel
import Foundation
import ToolQualification

public struct XcircuiteFlowToolSpec: Sendable, Hashable, Codable {
    public var qualificationRecord: FlowArtifactBinding?

    public init(
        qualificationRecord: FlowArtifactBinding? = nil
    ) {
        self.qualificationRecord = qualificationRecord
    }
}
