import Foundation
import PEXEngine

public struct XcircuitePEXPlanningTranslator: XcircuitePlanningProblemTranslating {
    public let source = XcircuitePlanningProblemSource.pexSummary
    private let builder: XcircuiteDiagnosticPlanningProblemBuilder

    public init() {
        builder = .init()
    }

    public func translate(
        _ context: XcircuitePlanningTranslationContext
    ) async throws -> XcircuitePlanningProblemDraft {
        let summary = try JSONDecoder().decode(
            PEXRunSummaryReport.self,
            from: context.summaryData
        )
        let metricReport = try context.metricReportData.map {
            try JSONDecoder().decode(PostLayoutComparisonReport.self, from: $0)
        }
        let draft = try builder.makePEXRecoveryDraft(
            runID: context.request.runID,
            summary: summary,
            summaryArtifactPath: context.summaryPath,
            layoutArtifactPath: context.layoutPath,
            sourceNetlistPath: context.request.sourceNetlistPath,
            technologyArtifactPath: context.technologyPath,
            metricReportPath: context.request.metricReportPath,
            metricReport: metricReport,
            actionDomainArtifactPath: context.actionDomainPath
        )
        return try XcircuiteExactDiagnosticSourceBinder().bind(
            draft: draft,
            source: source,
            summaryArtifact: context.summaryArtifact,
            summaryPath: context.summaryPath
        )
    }
}
