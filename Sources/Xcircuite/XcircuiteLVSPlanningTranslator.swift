import Foundation
import LVSEngine

public struct XcircuiteLVSPlanningTranslator: XcircuitePlanningProblemTranslating {
    public let source = XcircuitePlanningProblemSource.lvsSummary
    private let builder: XcircuiteDiagnosticPlanningProblemBuilder

    public init() {
        builder = .init()
    }

    public func translate(
        _ context: XcircuitePlanningTranslationContext
    ) async throws -> XcircuitePlanningProblemDraft {
        let summary = try JSONDecoder().decode(
            LVSRunSummaryReport.self,
            from: context.summaryData
        )
        let repairHints = try context.repairHintData.map {
            try JSONDecoder().decode(LVSRepairHintReport.self, from: $0)
        }
        let draft = try builder.makeLVSRepairDraft(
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
