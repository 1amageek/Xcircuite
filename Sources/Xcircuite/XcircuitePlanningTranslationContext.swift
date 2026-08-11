import Foundation
import DesignFlowKernel

public struct XcircuitePlanningTranslationContext: Sendable, Hashable {
    public let request: XcircuitePlanningProblemGenerationRequest
    public let summaryPath: String
    public let summaryData: Data
    public let layoutPath: String?
    public let technologyPath: String?
    public let repairHintPath: String?
    public let repairHintData: Data?
    public let metricReportData: Data?
    public let actionDomainPath: String?
    public let summaryArtifact: FlowArtifactBinding?

    public init(
        request: XcircuitePlanningProblemGenerationRequest,
        summaryPath: String,
        summaryData: Data,
        layoutPath: String?,
        technologyPath: String?,
        repairHintPath: String?,
        repairHintData: Data?,
        metricReportData: Data?,
        actionDomainPath: String?,
        summaryArtifact: FlowArtifactBinding? = nil
    ) {
        self.request = request
        self.summaryPath = summaryPath
        self.summaryData = summaryData
        self.layoutPath = layoutPath
        self.technologyPath = technologyPath
        self.repairHintPath = repairHintPath
        self.repairHintData = repairHintData
        self.metricReportData = metricReportData
        self.actionDomainPath = actionDomainPath
        self.summaryArtifact = summaryArtifact
    }
}
