import Foundation
import CircuiteFoundation
import DesignFlowKernel

public struct XcircuiteParameterCandidatePlanSynthesizer: Sendable {
    private let workspaceStore: XcircuiteWorkspaceStore
    private let artifactStore: XcircuitePlanningArtifactStore

    public init(
        workspaceStore: XcircuiteWorkspaceStore,
        artifactStore: XcircuitePlanningArtifactStore
    ) {
        self.workspaceStore = workspaceStore
        self.artifactStore = artifactStore
    }

    public func synthesizeCandidatePlan(
        request: XcircuiteParameterCandidatePlanSynthesisRequest,
        projectRoot: URL
    ) async throws -> XcircuiteParameterCandidatePlanSynthesisResult {
        try FlowIdentifierValidator().validate(request.runID, kind: .runID)
        if let rank = request.rank, rank <= 0 {
            throw XcircuiteParameterCandidatePlanSynthesisError.invalidRank(rank)
        }
        let manifest = try await loadRunManifest(runID: request.runID)
        let problemBinding = try await requiredBinding(
            explicitPath: request.problemPath,
            artifactID: request.problemArtifactID ?? XcircuitePlanningArtifactStore.problemArtifactID,
            manifest: manifest,
            runID: request.runID,
            projectRoot: projectRoot,
            expectedFormat: .json,
            missingError: .missingProblemReference
        )
        let candidatesBinding = try await requiredBinding(
            explicitPath: request.parameterCandidatesPath,
            artifactID: request.parameterCandidatesArtifactID ?? XcircuitePlanningArtifactStore.parameterCandidatesArtifactID,
            manifest: manifest,
            runID: request.runID,
            projectRoot: projectRoot,
            expectedFormat: .text,
            missingError: .missingParameterCandidatesReference
        )
        let problemPath = problemBinding.path
        let candidatesPath = candidatesBinding.path
        let problemData = try await workspaceStore.loadArtifactContent(for: problemBinding)
        let problem = try JSONDecoder().decode(XcircuiteCircuitPlanningProblem.self, from: problemData)
        guard problem.runID == request.runID else {
            throw XcircuiteParameterCandidatePlanSynthesisError.runMismatch(
                expected: request.runID,
                actual: problem.runID
            )
        }
        let candidates = try await readParameterCandidates(binding: candidatesBinding)
        let feedbackSummary = try await loadRejectedPlanFeedback(
            request: request,
            manifest: manifest,
            projectRoot: projectRoot
        )
        let feedbackWeighting = try feedbackWeighting(from: problem.costModel)
        let selection = try selectCandidate(
            candidates,
            candidateID: request.candidateID,
            rank: request.rank,
            strategy: request.strategy,
            runID: request.runID,
            problemID: problem.problemID,
            parameterCandidatesPath: candidatesPath,
            feedbackSummary: feedbackSummary,
            feedbackWeighting: feedbackWeighting,
            includeRejectedCandidates: request.includeRejectedCandidates
        )
        let candidate = selection.candidate
        guard candidate.runID == request.runID else {
            throw XcircuiteParameterCandidatePlanSynthesisError.runMismatch(
                expected: request.runID,
                actual: candidate.runID
            )
        }
        guard candidate.problemID == problem.problemID else {
            throw XcircuiteParameterCandidatePlanSynthesisError.problemMismatch(
                expected: problem.problemID,
                actual: candidate.problemID
            )
        }
        guard let sourceAction = problem.candidateActions.first(where: { $0.actionID == candidate.sourceActionID }) else {
            throw XcircuiteParameterCandidatePlanSynthesisError.sourceActionNotFound(
                actionID: candidate.sourceActionID
            )
        }

        let plan = try makeCandidatePlan(
            problem: problem,
            problemPath: problemPath,
            candidatesPath: candidatesPath,
            candidate: candidate,
            sourceAction: sourceAction,
            strategy: request.strategy
        )
        let selectionTraceReference = try await artifactStore.persistParameterCandidateSelectionTrace(
            selection.trace,
            runID: request.runID,
            projectRoot: projectRoot
        )
        let reference = try await artifactStore.persistCandidatePlan(
            plan,
            runID: request.runID,
            projectRoot: projectRoot
        )
        return XcircuiteParameterCandidatePlanSynthesisResult(
            status: "generated",
            runID: request.runID,
            problemID: problem.problemID,
            selectedCandidateID: candidate.candidateID,
            selectedCandidateRank: candidate.rank,
            planID: plan.planID,
            executionReadiness: plan.executionReadiness,
            problemPath: problemPath,
            parameterCandidatesPath: candidatesPath,
            rejectedPlanFeedback: feedbackSummary.recordCount > 0 ? feedbackSummary : nil,
            skippedRejectedCandidateIDs: selection.skippedRejectedCandidateIDs.isEmpty
                ? nil
                : selection.skippedRejectedCandidateIDs,
            selectionTrace: selection.trace,
            selectionTraceArtifact: selectionTraceReference,
            candidatePlanArtifact: reference
        )
    }

    public func makeCandidatePlan(
        problem: XcircuiteCircuitPlanningProblem,
        problemPath: String,
        candidatesPath: String,
        candidate: XcircuiteParameterCandidate,
        sourceAction: XcircuitePlanningCandidateAction,
        strategy: String = "parameter-candidate-to-netlist-edit"
    ) throws -> XcircuitePlanningCandidateDraft {
        let planID = try identifier("\(problem.problemID)-\(candidate.candidateID)-edit-plan")
        let netlistRef = selectedNetlistReference(problem: problem, sourceAction: sourceAction)
        var blockers: [String] = []
        if netlistRef == nil {
            blockers.append("missing-input-ref:source-netlist")
        }
        let readiness = blockers.isEmpty ? "ready" : "blocked"
        let step = XcircuiteCandidatePlanStep(
            stepID: try identifier("\(planID)-step-1"),
            order: 1,
            actionID: "\(candidate.sourceActionID)-apply-\(candidate.rank)",
            domainID: "simulation-analysis",
            operationID: "simulation.set-netlist-parameters",
            maturity: "implemented",
            readiness: readiness,
            sourceObjectiveIDs: candidate.sourceObjectiveIDs,
            requiredInputRefs: [netlistRef?.refID ?? "source-netlist-ref"],
            missingInputRefs: netlistRef == nil ? ["source-netlist-ref"] : [],
            verificationGates: candidate.verificationGates,
            reason: "Apply parameter candidate \(candidate.candidateID) to a SPICE netlist for verification.",
            parameterHints: parameterHints(
                sourceAction: sourceAction,
                candidate: candidate,
                candidatesPath: candidatesPath,
                netlistRef: netlistRef
            ),
            blockers: blockers
        )
        let reviewProjection = XcircuiteCandidatePlanReviewProjection()
        return XcircuitePlanningCandidateDraft(
            planID: planID,
            problemID: problem.problemID,
            runID: problem.runID,
            strategy: strategy,
            executionReadiness: readiness,
            sourceProblemRef: XcircuitePlanningReference(
                refID: "planning-problem",
                kind: "planning-problem",
                path: problemPath,
                artifactID: XcircuitePlanningArtifactStore.problemArtifactID
            ),
            assumptions: reviewProjection.assumptions(from: problem),
            riskClassifications: reviewProjection.riskClassifications(
                from: problem,
                steps: [step]
            ),
            steps: [step],
            verificationGates: problem.verificationGates,
            constraints: problem.constraints,
            unresolvedObjectives: readiness == "ready" ? [] : candidate.sourceObjectiveIDs,
            blockers: blockers
        )
    }

    private func parameterHints(
        sourceAction: XcircuitePlanningCandidateAction,
        candidate: XcircuiteParameterCandidate,
        candidatesPath: String,
        netlistRef: XcircuitePlanningReference?
    ) -> [String: PlanningParameterValue] {
        var hints = sourceAction.parameterHints
        hints["sourceParameterCandidateID"] = .text(candidate.candidateID)
        hints["sourceParameterCandidateRank"] = .scalar(Double(candidate.rank))
        hints["sourceParameterCandidatesPath"] = .text(candidatesPath)
        hints["assignments"] = .parameterAssignments(candidate.assignments)
        if let netlistRef {
            hints["netlistRef"] = .text(netlistRef.refID)
            if let path = netlistRef.path {
                hints["netlistPath"] = .text(path)
            }
            if let artifactID = netlistRef.artifactID {
                hints["netlistArtifactID"] = .text(artifactID)
            }
        }
        return hints
    }

    private func selectedNetlistReference(
        problem: XcircuiteCircuitPlanningProblem,
        sourceAction: XcircuitePlanningCandidateAction
    ) -> XcircuitePlanningReference? {
        let references = problem.sourceRefs + problem.initialStateRefs
        let explicitRefID = stringHint("netlistRef", sourceAction: sourceAction)
            ?? stringHint("netlistRefID", sourceAction: sourceAction)
            ?? stringHint("sourceNetlistRef", sourceAction: sourceAction)
        if let explicitRefID,
           let reference = references.first(where: { $0.refID == explicitRefID }) {
            return reference
        }
        for refID in sourceAction.requiredInputRefs {
            if let reference = references.first(where: { $0.refID == refID && isNetlist($0) }) {
                return reference
            }
        }
        return references.first(where: isNetlist)
    }

    private func isNetlist(_ reference: XcircuitePlanningReference) -> Bool {
        let kind = reference.kind.lowercased()
        return kind.contains("netlist") || kind.contains("spice")
    }

    private func stringHint(
        _ key: String,
        sourceAction: XcircuitePlanningCandidateAction
    ) -> String? {
        guard case .text(let value) = sourceAction.parameterHints[key] else {
            return nil
        }
        return value
    }

    private func selectCandidate(
        _ candidates: [XcircuiteParameterCandidate],
        candidateID: String?,
        rank: Int?,
        strategy: String,
        runID: String,
        problemID: String,
        parameterCandidatesPath: String,
        feedbackSummary: XcircuiteRejectedPlanFeedbackSummary,
        feedbackWeighting: XcircuiteParameterCandidateFeedbackWeighting,
        includeRejectedCandidates: Bool
    ) throws -> ParameterCandidateSelection {
        let sorted = candidates.sorted {
            if $0.rank != $1.rank {
                return $0.rank < $1.rank
            }
            return $0.candidateID < $1.candidateID
        }
        let excludedCandidateIDs = Set(feedbackSummary.excludedCandidateIDs)
        let feedbackByCandidateID = Dictionary(
            uniqueKeysWithValues: feedbackSummary.candidateFeedback.map { ($0.candidateID, $0) }
        )
        if let candidateID,
           let candidate = sorted.first(where: { $0.candidateID == candidateID }) {
            try validateCandidateFeedback(
                candidate,
                excludedCandidateIDs: excludedCandidateIDs,
                feedbackSummary: feedbackSummary,
                includeRejectedCandidates: includeRejectedCandidates
            )
            return ParameterCandidateSelection(
                candidate: candidate,
                skippedRejectedCandidateIDs: [],
                trace: selectionTrace(
                    candidates: sorted,
                    feedbackByCandidateID: feedbackByCandidateID,
                    globalFeedback: feedbackSummary.globalFeedback,
                    selectedCandidateID: candidate.candidateID,
                    runID: runID,
                    problemID: problemID,
                    strategy: strategy,
                    parameterCandidatesPath: parameterCandidatesPath,
                    rejectedPlansPath: feedbackSummary.rejectedPlansPath,
                    feedbackWeighting: feedbackWeighting,
                    includeRejectedCandidates: includeRejectedCandidates,
                    explicitCandidateID: candidateID,
                    explicitRank: rank
                )
            )
        }
        if let rank,
           let candidate = sorted.first(where: { $0.rank == rank }) {
            try validateCandidateFeedback(
                candidate,
                excludedCandidateIDs: excludedCandidateIDs,
                feedbackSummary: feedbackSummary,
                includeRejectedCandidates: includeRejectedCandidates
            )
            return ParameterCandidateSelection(
                candidate: candidate,
                skippedRejectedCandidateIDs: [],
                trace: selectionTrace(
                    candidates: sorted,
                    feedbackByCandidateID: feedbackByCandidateID,
                    globalFeedback: feedbackSummary.globalFeedback,
                    selectedCandidateID: candidate.candidateID,
                    runID: runID,
                    problemID: problemID,
                    strategy: strategy,
                    parameterCandidatesPath: parameterCandidatesPath,
                    rejectedPlansPath: feedbackSummary.rejectedPlansPath,
                    feedbackWeighting: feedbackWeighting,
                    includeRejectedCandidates: includeRejectedCandidates,
                    explicitCandidateID: candidateID,
                    explicitRank: rank
                )
            )
        }
        if candidateID == nil, rank == nil {
            let scores = selectionScores(
                candidates: sorted,
                feedbackByCandidateID: feedbackByCandidateID,
                globalFeedback: feedbackSummary.globalFeedback,
                selectedCandidateID: nil,
                feedbackWeighting: feedbackWeighting,
                includeRejectedCandidates: includeRejectedCandidates
            )
            let scoreByCandidateID = Dictionary(uniqueKeysWithValues: scores.map { ($0.candidateID, $0) })
            let skipped = scores
                .filter { $0.selectionState == "excluded" }
                .map(\.candidateID)
            let eligibleCandidates = sorted.filter { candidate in
                scoreByCandidateID[candidate.candidateID]?.selectionState != "excluded"
            }
            if let candidate = eligibleCandidates.min(by: { lhs, rhs in
                candidateSelectionSort(
                    lhs: lhs,
                    rhs: rhs,
                    scoreByCandidateID: scoreByCandidateID
                )
            }) {
                return ParameterCandidateSelection(
                    candidate: candidate,
                    skippedRejectedCandidateIDs: skipped,
                    trace: selectionTrace(
                        candidates: sorted,
                        feedbackByCandidateID: feedbackByCandidateID,
                        globalFeedback: feedbackSummary.globalFeedback,
                        selectedCandidateID: candidate.candidateID,
                        runID: runID,
                        problemID: problemID,
                        strategy: strategy,
                        parameterCandidatesPath: parameterCandidatesPath,
                        rejectedPlansPath: feedbackSummary.rejectedPlansPath,
                        feedbackWeighting: feedbackWeighting,
                        includeRejectedCandidates: includeRejectedCandidates,
                        explicitCandidateID: nil,
                        explicitRank: nil
                    )
                )
            }
            if !skipped.isEmpty {
                throw XcircuiteParameterCandidatePlanSynthesisError.noEligibleCandidateAfterFeedback(
                    excludedCandidateIDs: skipped
                )
            }
        }
        throw XcircuiteParameterCandidatePlanSynthesisError.candidateNotFound(
            candidateID: candidateID,
            rank: rank
        )
    }

    private func candidateSelectionSort(
        lhs: XcircuiteParameterCandidate,
        rhs: XcircuiteParameterCandidate,
        scoreByCandidateID: [String: XcircuiteParameterCandidateSelectionScore]
    ) -> Bool {
        let lhsScore = scoreByCandidateID[lhs.candidateID]?.totalScore ?? lhs.normalizedCost
        let rhsScore = scoreByCandidateID[rhs.candidateID]?.totalScore ?? rhs.normalizedCost
        if lhsScore != rhsScore {
            return lhsScore < rhsScore
        }
        if lhs.normalizedCost != rhs.normalizedCost {
            return lhs.normalizedCost < rhs.normalizedCost
        }
        if lhs.rank != rhs.rank {
            return lhs.rank < rhs.rank
        }
        return lhs.candidateID < rhs.candidateID
    }

    private func selectionTrace(
        candidates: [XcircuiteParameterCandidate],
        feedbackByCandidateID: [String: XcircuiteRejectedPlanCandidateFeedback],
        globalFeedback: [XcircuiteRejectedPlanGlobalFeedback],
        selectedCandidateID: String,
        runID: String,
        problemID: String,
        strategy: String,
        parameterCandidatesPath: String,
        rejectedPlansPath: String?,
        feedbackWeighting: XcircuiteParameterCandidateFeedbackWeighting,
        includeRejectedCandidates: Bool,
        explicitCandidateID: String?,
        explicitRank: Int?
    ) -> XcircuiteParameterCandidateSelectionTrace {
        let scores = selectionScores(
            candidates: candidates,
            feedbackByCandidateID: feedbackByCandidateID,
            globalFeedback: globalFeedback,
            selectedCandidateID: selectedCandidateID,
            feedbackWeighting: feedbackWeighting,
            includeRejectedCandidates: includeRejectedCandidates
        )
        let selectedTotalScore = scores.first(where: { $0.candidateID == selectedCandidateID })?.totalScore ?? 0
        return XcircuiteParameterCandidateSelectionTrace(
            runID: runID,
            problemID: problemID,
            strategy: strategy,
            parameterCandidatesPath: parameterCandidatesPath,
            rejectedPlansPath: rejectedPlansPath,
            feedbackWeighting: feedbackWeighting,
            includeRejectedCandidates: includeRejectedCandidates,
            explicitCandidateID: explicitCandidateID,
            explicitRank: explicitRank,
            selectedCandidateID: selectedCandidateID,
            selectedTotalScore: selectedTotalScore,
            rankedCandidates: scores
        )
    }

    private func selectionScores(
        candidates: [XcircuiteParameterCandidate],
        feedbackByCandidateID: [String: XcircuiteRejectedPlanCandidateFeedback],
        globalFeedback: [XcircuiteRejectedPlanGlobalFeedback],
        selectedCandidateID: String?,
        feedbackWeighting: XcircuiteParameterCandidateFeedbackWeighting,
        includeRejectedCandidates: Bool
    ) -> [XcircuiteParameterCandidateSelectionScore] {
        candidates.map { candidate in
            let feedback = feedbackByCandidateID[candidate.candidateID]
            let matchedGlobalFeedback = XcircuiteRejectedPlanGateFeedbackMatcher().matchedCandidateFeedback(
                candidateID: candidate.candidateID,
                verificationGates: candidate.verificationGates,
                globalFeedback: globalFeedback
            )
            let excluded = isExcludedByFeedback(
                feedback,
                includeRejectedCandidates: includeRejectedCandidates
            )
            let candidatePenalty = feedbackPenaltyBreakdown(
                feedback,
                feedbackWeighting: feedbackWeighting,
                includeRejectedCandidates: includeRejectedCandidates
            )
            let globalPenalty = globalFeedbackPenaltyBreakdown(
                matchedGlobalFeedback,
                feedbackWeighting: feedbackWeighting
            )
            let penalty = FeedbackPenaltyBreakdown(
                total: candidatePenalty.total + globalPenalty.total,
                components: candidatePenalty.components + globalPenalty.components
            )
            let selectionState: String
            if excluded {
                selectionState = "excluded"
            } else if candidate.candidateID == selectedCandidateID {
                selectionState = "selected"
            } else {
                selectionState = "eligible"
            }
            return XcircuiteParameterCandidateSelectionScore(
                candidateID: candidate.candidateID,
                rank: candidate.rank,
                baseCost: candidate.normalizedCost,
                feedbackPenalty: penalty.total,
                totalScore: candidate.normalizedCost + penalty.total,
                feedbackPenaltyComponents: penalty.components,
                selectionState: selectionState,
                feedbackStatuses: feedback?.statuses ?? [],
                failedGateIDs: unique((feedback?.failedGateIDs ?? []) + (matchedGlobalFeedback?.failedGateIDs ?? [])),
                diagnosticCodes: unique(
                    (feedback?.diagnosticCodes ?? []) + (matchedGlobalFeedback?.diagnosticCodes ?? [])
                ),
                nextActions: unique((feedback?.nextActions ?? []) + (matchedGlobalFeedback?.nextActions ?? [])),
                exclusionReason: excluded ? "rejected-feedback" : nil
            )
        }
        .sorted { lhs, rhs in
            if lhs.selectionState == "excluded", rhs.selectionState != "excluded" {
                return false
            }
            if lhs.selectionState != "excluded", rhs.selectionState == "excluded" {
                return true
            }
            if lhs.totalScore != rhs.totalScore {
                return lhs.totalScore < rhs.totalScore
            }
            if lhs.rank != rhs.rank {
                return lhs.rank < rhs.rank
            }
            return lhs.candidateID < rhs.candidateID
        }
    }

    private func isExcludedByFeedback(
        _ feedback: XcircuiteRejectedPlanCandidateFeedback?,
        includeRejectedCandidates: Bool
    ) -> Bool {
        guard !includeRejectedCandidates else {
            return false
        }
        return feedback?.statuses.contains("rejected") == true
    }

    private func feedbackPenaltyBreakdown(
        _ feedback: XcircuiteRejectedPlanCandidateFeedback?,
        feedbackWeighting: XcircuiteParameterCandidateFeedbackWeighting,
        includeRejectedCandidates: Bool
    ) -> FeedbackPenaltyBreakdown {
        guard let feedback else {
            return FeedbackPenaltyBreakdown(total: 0, components: [])
        }
        var components: [XcircuiteParameterCandidateFeedbackPenaltyComponent] = []
        if feedback.statuses.contains("rejected") {
            let value = includeRejectedCandidates
                ? feedbackWeighting.rejectedRetryPenalty
                : feedbackWeighting.rejectedExclusionPenalty
            components.append(XcircuiteParameterCandidateFeedbackPenaltyComponent(
                componentID: includeRejectedCandidates ? "feedback.rejected.retry" : "feedback.rejected.exclusion",
                itemCount: 1,
                unitPenalty: value,
                appliedPenalty: value
            ))
        }
        if feedback.statuses.contains("blocked") {
            components.append(XcircuiteParameterCandidateFeedbackPenaltyComponent(
                componentID: "feedback.blocked",
                itemCount: 1,
                unitPenalty: feedbackWeighting.blockedPenalty,
                appliedPenalty: feedbackWeighting.blockedPenalty
            ))
        }
        components.append(cappedPenaltyComponent(
            componentID: "feedback.failed-gate",
            itemCount: feedback.failedGateIDs.count,
            unitPenalty: feedbackWeighting.failedGatePenaltyPerItem,
            cap: feedbackWeighting.failedGatePenaltyCap
        ))
        components.append(cappedPenaltyComponent(
            componentID: "feedback.diagnostic",
            itemCount: feedback.diagnosticCodes.count,
            unitPenalty: feedbackWeighting.diagnosticPenaltyPerItem,
            cap: feedbackWeighting.diagnosticPenaltyCap
        ))
        components.append(cappedPenaltyComponent(
            componentID: "feedback.next-action",
            itemCount: feedback.nextActions.count,
            unitPenalty: feedbackWeighting.nextActionPenaltyPerItem,
            cap: feedbackWeighting.nextActionPenaltyCap
        ))
        let applied = components.filter { $0.itemCount > 0 || $0.appliedPenalty > 0 }
        return FeedbackPenaltyBreakdown(
            total: applied.map(\.appliedPenalty).reduce(0, +),
            components: applied
        )
    }

    private func globalFeedbackPenaltyBreakdown(
        _ feedback: XcircuiteRejectedPlanCandidateFeedback?,
        feedbackWeighting: XcircuiteParameterCandidateFeedbackWeighting
    ) -> FeedbackPenaltyBreakdown {
        guard let feedback else {
            return FeedbackPenaltyBreakdown(total: 0, components: [])
        }
        let components = [
            cappedPenaltyComponent(
                componentID: "feedback.global.failed-gate",
                itemCount: feedback.failedGateIDs.count,
                unitPenalty: feedbackWeighting.failedGatePenaltyPerItem,
                cap: feedbackWeighting.failedGatePenaltyCap
            ),
            cappedPenaltyComponent(
                componentID: "feedback.global.diagnostic",
                itemCount: feedback.diagnosticCodes.count,
                unitPenalty: feedbackWeighting.diagnosticPenaltyPerItem,
                cap: feedbackWeighting.diagnosticPenaltyCap
            ),
            cappedPenaltyComponent(
                componentID: "feedback.global.next-action",
                itemCount: feedback.nextActions.count,
                unitPenalty: feedbackWeighting.nextActionPenaltyPerItem,
                cap: feedbackWeighting.nextActionPenaltyCap
            ),
        ]
        let applied = components.filter { $0.itemCount > 0 || $0.appliedPenalty > 0 }
        return FeedbackPenaltyBreakdown(
            total: applied.map(\.appliedPenalty).reduce(0, +),
            components: applied
        )
    }

    private func cappedPenaltyComponent(
        componentID: String,
        itemCount: Int,
        unitPenalty: Double,
        cap: Double
    ) -> XcircuiteParameterCandidateFeedbackPenaltyComponent {
        let rawPenalty = Double(itemCount) * unitPenalty
        return XcircuiteParameterCandidateFeedbackPenaltyComponent(
            componentID: componentID,
            itemCount: itemCount,
            unitPenalty: unitPenalty,
            cap: cap,
            appliedPenalty: min(rawPenalty, cap)
        )
    }

    private func feedbackWeighting(
        from costModel: XcircuitePlanningCostModel
    ) throws -> XcircuiteParameterCandidateFeedbackWeighting {
        var weighting = XcircuiteParameterCandidateFeedbackWeighting.defaultPolicy()
        var sourceTermIDs: [String] = []
        for term in costModel.terms {
            guard term.weight >= 0, term.weight.isFinite else {
                throw XcircuiteParameterCandidatePlanSynthesisError.invalidFeedbackWeight(
                    termID: term.termID,
                    weight: term.weight
                )
            }
            switch term.termID {
            case "feedback.rejected.exclusion":
                weighting.rejectedExclusionPenalty = term.weight
                sourceTermIDs.append(term.termID)
            case "feedback.rejected.retry":
                weighting.rejectedRetryPenalty = term.weight
                sourceTermIDs.append(term.termID)
            case "feedback.blocked":
                weighting.blockedPenalty = term.weight
                sourceTermIDs.append(term.termID)
            case "feedback.failed-gate":
                weighting.failedGatePenaltyPerItem = term.weight
                sourceTermIDs.append(term.termID)
            case "feedback.failed-gate.cap":
                weighting.failedGatePenaltyCap = term.weight
                sourceTermIDs.append(term.termID)
            case "feedback.diagnostic":
                weighting.diagnosticPenaltyPerItem = term.weight
                sourceTermIDs.append(term.termID)
            case "feedback.diagnostic.cap":
                weighting.diagnosticPenaltyCap = term.weight
                sourceTermIDs.append(term.termID)
            case "feedback.next-action":
                weighting.nextActionPenaltyPerItem = term.weight
                sourceTermIDs.append(term.termID)
            case "feedback.next-action.cap":
                weighting.nextActionPenaltyCap = term.weight
                sourceTermIDs.append(term.termID)
            default:
                continue
            }
        }
        if !sourceTermIDs.isEmpty {
            weighting.source = "planning-cost-model"
            weighting.sourceTermIDs = unique(sourceTermIDs)
        }
        return weighting
    }

    private func validateCandidateFeedback(
        _ candidate: XcircuiteParameterCandidate,
        excludedCandidateIDs: Set<String>,
        feedbackSummary: XcircuiteRejectedPlanFeedbackSummary,
        includeRejectedCandidates: Bool
    ) throws {
        guard !includeRejectedCandidates,
              excludedCandidateIDs.contains(candidate.candidateID),
              let feedback = feedbackSummary.candidateFeedback.first(where: {
                  $0.candidateID == candidate.candidateID
              }) else {
            return
        }
        throw XcircuiteParameterCandidatePlanSynthesisError.candidateRejectedByFeedback(
            candidateID: candidate.candidateID,
            statuses: feedback.statuses,
            failedGateIDs: feedback.failedGateIDs
        )
    }

    private func loadRejectedPlanFeedback(
        request: XcircuiteParameterCandidatePlanSynthesisRequest,
        manifest: FlowRunManifest,
        projectRoot: URL
    ) async throws -> XcircuiteRejectedPlanFeedbackSummary {
        let binding = try await optionalRejectedPlansBinding(
            request: request,
            manifest: manifest,
            projectRoot: projectRoot
        )
        guard let binding else {
            return XcircuiteRejectedPlanFeedbackSummary(
                runID: request.runID,
                rejectedPlansPath: nil,
                recordCount: 0,
                candidateFeedback: [],
                excludedCandidateIDs: []
            )
        }
        let path = binding.path
        let records = try await readRejectedPlanRecords(binding: binding)
        if let mismatched = records.first(where: { $0.runID != request.runID }) {
            throw XcircuiteParameterCandidatePlanSynthesisError.runMismatch(
                expected: request.runID,
                actual: mismatched.runID
            )
        }
        return XcircuiteRejectedPlanFeedbackBuilder().makeFeedbackSummary(
            runID: request.runID,
            path: path,
            records: records
        )
    }

    private func optionalRejectedPlansBinding(
        request: XcircuiteParameterCandidatePlanSynthesisRequest,
        manifest: FlowRunManifest,
        projectRoot: URL
    ) async throws -> FlowArtifactBinding? {
        if let path = request.rejectedPlansPath {
            return try await verifiedExplicitBinding(
                path,
                artifactID: request.rejectedPlansArtifactID,
                manifest: manifest,
                runID: request.runID,
                projectRoot: projectRoot,
                expectedFormat: .text
            )
        }
        let artifactID = request.rejectedPlansArtifactID ?? XcircuitePlanningArtifactStore.rejectedPlansArtifactID
        return try await verifiedManifestArtifactBinding(
            artifactID: artifactID,
            expectedFormat: .text,
            manifest: manifest,
            runID: request.runID,
            projectRoot: projectRoot
        )
    }

    private func readParameterCandidates(binding: FlowArtifactBinding) async throws -> [XcircuiteParameterCandidate] {
        let path = binding.path
        let data = try await workspaceStore.loadArtifactContent(for: binding)
        guard let text = String(data: data, encoding: .utf8) else {
            throw XcircuiteParameterCandidatePlanSynthesisError.invalidJSONLine(path: path, line: 1)
        }
        var candidates: [XcircuiteParameterCandidate] = []
        for (index, line) in text.split(separator: "\n").enumerated() {
            do {
                let data = Data(String(line).utf8)
                candidates.append(try JSONDecoder().decode(XcircuiteParameterCandidate.self, from: data))
            } catch {
                throw XcircuiteParameterCandidatePlanSynthesisError.invalidJSONLine(path: path, line: index + 1)
            }
        }
        return candidates
    }

    private func readRejectedPlanRecords(binding: FlowArtifactBinding) async throws -> [XcircuiteRejectedPlanRecord] {
        let path = binding.path
        let data = try await workspaceStore.loadArtifactContent(for: binding)
        guard let text = String(data: data, encoding: .utf8) else {
            throw XcircuiteParameterCandidatePlanSynthesisError.invalidRejectedPlanJSONLine(path: path, line: 1)
        }
        var records: [XcircuiteRejectedPlanRecord] = []
        for (index, line) in text.split(separator: "\n").enumerated() {
            do {
                let data = Data(String(line).utf8)
                records.append(try JSONDecoder().decode(XcircuiteRejectedPlanRecord.self, from: data))
            } catch {
                throw XcircuiteParameterCandidatePlanSynthesisError.invalidRejectedPlanJSONLine(
                    path: path,
                    line: index + 1
                )
            }
        }
        return records
    }

    private func loadRunManifest(runID: String) async throws -> FlowRunManifest {
        return try await workspaceStore.loadRunManifest(runID: runID)
    }

    private func requiredBinding(
        explicitPath: String?,
        artifactID: String?,
        manifest: FlowRunManifest,
        runID: String,
        projectRoot: URL,
        expectedFormat: ArtifactFormat,
        missingError: XcircuiteParameterCandidatePlanSynthesisError
    ) async throws -> FlowArtifactBinding {
        if let explicitPath {
            return try await verifiedExplicitBinding(
                explicitPath,
                artifactID: artifactID,
                manifest: manifest,
                runID: runID,
                projectRoot: projectRoot,
                expectedFormat: expectedFormat
            )
        }
        guard let artifactID else {
            throw missingError
        }
        guard let binding = try await verifiedManifestArtifactBinding(
            artifactID: artifactID,
            expectedFormat: expectedFormat,
            manifest: manifest,
            runID: runID,
            projectRoot: projectRoot
        ) else {
            throw XcircuiteParameterCandidatePlanSynthesisError.artifactNotFound(
                runID: runID,
                artifactID: artifactID
            )
        }
        return binding
    }

    private func verifiedExplicitBinding(
        _ explicitPath: String,
        artifactID: String?,
        manifest: FlowRunManifest,
        runID: String,
        projectRoot: URL,
        expectedFormat: ArtifactFormat
    ) async throws -> FlowArtifactBinding {
        let matches = manifest.artifacts.filter { $0.path == explicitPath }
        guard matches.count <= 1 else {
            throw XcircuiteParameterCandidatePlanSynthesisError.invalidArtifactReference(
                path: explicitPath,
                reason: "multiple manifest artifacts reference the same explicit path."
            )
        }
        let binding: FlowArtifactBinding
        if let match = matches.first {
            binding = match
        } else {
            binding = try await workspaceStore.makeArtifactBinding(
                forProjectRelativePath: explicitPath,
                logicalID: artifactID,
                kind: .other,
                format: expectedFormat
            )
        }
        try await validateArtifactBinding(
            binding,
            expectedArtifactID: artifactID,
            expectedFormat: expectedFormat,
            runID: runID,
            projectRoot: projectRoot
        )
        return binding
    }

    private func verifiedManifestArtifactBinding(
        artifactID: String,
        expectedFormat: ArtifactFormat,
        manifest: FlowRunManifest,
        runID: String,
        projectRoot: URL
    ) async throws -> FlowArtifactBinding? {
        let matches = manifest.artifacts.filter { $0.artifactID == artifactID }
        guard !matches.isEmpty else {
            return nil
        }
        guard matches.count == 1 else {
            throw XcircuiteParameterCandidatePlanSynthesisError.invalidArtifactReference(
                path: artifactID,
                reason: "run manifest contains \(matches.count) artifacts with the same artifact ID."
            )
        }
        let binding = matches[0]
        try await validateArtifactBinding(
            binding,
            expectedArtifactID: artifactID,
            expectedFormat: expectedFormat,
            runID: runID,
            projectRoot: projectRoot
        )
        return binding
    }

    private func validateArtifactBinding(
        _ binding: FlowArtifactBinding,
        expectedArtifactID: String?,
        expectedFormat: ArtifactFormat,
        runID: String,
        projectRoot: URL
    ) async throws {
        if let expectedArtifactID, binding.logicalID != expectedArtifactID {
            throw XcircuiteParameterCandidatePlanSynthesisError.invalidArtifactReference(
                path: binding.availabilityDescription,
                reason: "artifactID does not match requested \(expectedArtifactID)."
            )
        }
        guard binding.kind == .other, binding.format == expectedFormat else {
            throw XcircuiteParameterCandidatePlanSynthesisError.invalidArtifactReference(
                path: binding.availabilityDescription,
                reason: "expected \(expectedFormat.rawValue) artifact, got \(binding.kind.rawValue)/\(binding.format.rawValue)."
            )
        }
        let integrity = await workspaceStore.verifyArtifact(binding)
        guard integrity.isVerified else {
            throw XcircuiteParameterCandidatePlanSynthesisError.artifactIntegrityFailed(
                path: binding.availabilityDescription,
                status: integrity.flowVerificationStatus,
                message: integrity.diagnosticMessage
            )
        }
    }

    private func identifier(_ rawValue: String) throws -> String {
        let allowedScalars = CharacterSet(
            charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"
        )
        let sanitizedScalars = rawValue.unicodeScalars.map { scalar in
            allowedScalars.contains(scalar)
                ? String(scalar)
                : "-"
        }
        let collapsed = sanitizedScalars.joined()
            .split(separator: "-")
            .joined(separator: "-")
        let trimmed = String(collapsed.prefix(120)).trimmingCharacters(in: CharacterSet(charactersIn: ".-_"))
        let value = trimmed.isEmpty ? "parameter-candidate-edit-plan" : trimmed
        try FlowIdentifierValidator().validate(value, kind: .artifactID)
        return value
    }

    private func unique(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        return values.filter { value in
            guard !seen.contains(value) else {
                return false
            }
            seen.insert(value)
            return true
        }
    }

    private struct ParameterCandidateSelection: Sendable, Hashable {
        var candidate: XcircuiteParameterCandidate
        var skippedRejectedCandidateIDs: [String]
        var trace: XcircuiteParameterCandidateSelectionTrace
    }

    private struct FeedbackPenaltyBreakdown: Sendable, Hashable {
        var total: Double
        var components: [XcircuiteParameterCandidateFeedbackPenaltyComponent]
    }

}
