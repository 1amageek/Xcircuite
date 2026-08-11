import Foundation
import DesignFlowKernel

public struct XcircuiteCandidatePlanExecutionRequest: Codable, Sendable, Hashable {
    public var runID: String
    public var candidatePlanArtifact: FlowArtifactBinding?
    public var actor: String

    public init(
        runID: String,
        candidatePlanArtifact: FlowArtifactBinding? = nil,
        actor: String = "xcircuite-flow"
    ) {
        self.runID = runID
        self.candidatePlanArtifact = candidatePlanArtifact
        self.actor = actor
    }
}
