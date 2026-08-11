import DRCEngine
import Foundation

public struct XcircuiteDRCPlanningTranslator: XcircuitePlanningProblemTranslating {
    public let source = XcircuitePlanningProblemSource.drcSummary
    private let builder: XcircuiteDiagnosticPlanningProblemBuilder

    public init() {
        builder = .init()
    }

    public func translate(
        _ context: XcircuitePlanningTranslationContext
    ) async throws -> XcircuitePlanningProblemDraft {
        let summary = try JSONDecoder().decode(
            DRCRunSummaryReport.self,
            from: context.summaryData
        )
        let repairHints = try context.repairHintData.map {
            try JSONDecoder().decode(DRCRepairHintReport.self, from: $0)
        }
        let draft = try builder.makeDRCRepairDraft(
            runID: context.request.runID,
            summary: summary,
            summaryArtifactPath: context.summaryPath,
            layoutArtifactPath: context.layoutPath,
            layoutNetlistPath: context.request.layoutNetlistPath,
            schematicNetlistPath: context.request.schematicNetlistPath,
            repairHints: repairHints,
            repairHintArtifactPath: context.repairHintPath,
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
