import Foundation
import DesignFlowKernel

public struct XcircuiteCandidatePlanVerificationRequest: Codable, Sendable, Hashable {
    public var runID: String
    public var candidatePlanArtifact: FlowArtifactBinding?
    public var verificationMode: String

    public init(
        runID: String,
        candidatePlanArtifact: FlowArtifactBinding? = nil,
        verificationMode: String = "preflight"
    ) {
        self.runID = runID
        self.candidatePlanArtifact = candidatePlanArtifact
        self.verificationMode = verificationMode
    }
}
