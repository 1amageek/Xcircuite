import DesignFlowKernel

struct XcircuiteExactDiagnosticSourceBinder: Sendable {
    func bind(
        draft: XcircuitePlanningProblemDraft,
        source: XcircuitePlanningProblemSource,
        summaryArtifact: FlowArtifactBinding?,
        summaryPath: String
    ) throws -> XcircuitePlanningProblemDraft {
        guard let summaryArtifact else {
            throw XcircuiteExactDiagnosticSourceBindingError
                .missingExactSummaryArtifact(source: source)
        }

        var problem = draft.problem
        let matchingIndices = problem.sourceRefs.indices.filter {
            problem.sourceRefs[$0].refID == source.rawValue
        }
        guard matchingIndices.count == 1 else {
            if matchingIndices.isEmpty {
                throw XcircuiteExactDiagnosticSourceBindingError
                    .summaryReferenceMissing(refID: source.rawValue)
            }
            throw XcircuiteExactDiagnosticSourceBindingError
                .duplicateSummaryReference(
                    refID: source.rawValue,
                    count: matchingIndices.count
                )
        }

        let index = matchingIndices[0]
        problem.sourceRefs[index].path = summaryPath
        problem.sourceRefs[index].artifactID = summaryArtifact.reference.id.description
        problem.sourceRefs[index].metadata["artifactContentIdentity"] = .text(
            summaryArtifact.reference.id.description
        )
        problem.resumeContract.requiredArtifacts = Array(
            Set(
                problem.resumeContract.requiredArtifacts
                    + [summaryArtifact.reference.id.description]
            )
        ).sorted()
        return XcircuitePlanningProblemDraft(problem: problem)
    }
}
