import DesignFlowKernel
import Foundation

public struct XcircuiteGeneratedLayoutFailureLadderCollector: Sendable {
    private let reviewBundler: any FlowRunReviewBundling
    private let workspaceStore: XcircuiteWorkspaceStore
    private let identifierValidator: FlowIdentifierValidator
    private let stageClassifier: XcircuiteGeneratedLayoutSignoffStageClassifier

    public init(
        reviewBundler: any FlowRunReviewBundling,
        workspaceStore: XcircuiteWorkspaceStore,
        identifierValidator: FlowIdentifierValidator = FlowIdentifierValidator(),
        stageClassifier: XcircuiteGeneratedLayoutSignoffStageClassifier = XcircuiteGeneratedLayoutSignoffStageClassifier()
    ) {
        self.reviewBundler = reviewBundler
        self.workspaceStore = workspaceStore
        self.identifierValidator = identifierValidator
        self.stageClassifier = stageClassifier
    }

    public func collect(
        request: XcircuiteGeneratedLayoutFailureLadderRequest,
        projectRoot: URL
    ) async throws -> XcircuiteGeneratedLayoutFailureLadderReport {
        try validate(request)
        let ledger = try await workspaceStore.loadAttestedRunLedger(runID: request.runID)
        let manifest = try await workspaceStore.loadManifest()
        let workspaceID = try FlowWorkspaceID(rawValue: manifest.identity.projectID)
        let bundle = try await reviewBundler.makeReviewBundle(
            runID: request.runID,
            workspaceID: workspaceID
        )
        let stageNodes = makeStageNodes(
            request: request,
            ledger: ledger,
            bundle: bundle
        )
        guard let firstFailure = stageNodes.first(where: isFailureNode) else {
            throw XcircuiteGeneratedLayoutFailureLadderError.missingFailure(request.runID)
        }
        let markedStageNodes = markFailurePath(stageNodes, firstFailureOrder: firstFailure.order)
        return makeReport(
            request: request,
            ledger: ledger,
            bundle: bundle,
            stageNodes: markedStageNodes,
            reportArtifact: nil
        )
    }

    public func collectAndPersist(
        request: XcircuiteGeneratedLayoutFailureLadderRequest,
        projectRoot: URL
    ) async throws -> XcircuiteGeneratedLayoutFailureLadderReport {
        let reportWithoutSelfRef = try await collect(request: request, projectRoot: projectRoot)
        let reportPath = reportProjectRelativePath(runID: request.runID, ladderID: request.ladderID)
        let reportArtifact = try await workspaceStore.persistProjectJSON(
            reportWithoutSelfRef,
            id: request.ladderID,
            path: reportPath
        )

        var report = reportWithoutSelfRef
        report.reportArtifact = reportArtifact
        return report
    }

    private func validate(_ request: XcircuiteGeneratedLayoutFailureLadderRequest) throws {
        guard request.schemaVersion == 1 else {
            throw XcircuiteGeneratedLayoutFailureLadderError.unsupportedSchemaVersion(request.schemaVersion)
        }
        try identifierValidator.validate(request.ladderID, kind: .artifactID)
        try identifierValidator.validate(request.runID, kind: .runID)
        for stageID in request.expectedStageFamilies.keys {
            try identifierValidator.validate(stageID, kind: .stageID)
        }
    }

    private func makeStageNodes(
        request: XcircuiteGeneratedLayoutFailureLadderRequest,
        ledger: FlowRunLedger,
        bundle: FlowRunReviewBundle
    ) -> [XcircuiteGeneratedLayoutFailureLadderReport.StageNode] {
        ledger.stages.enumerated().map { offset, stage in
            let artifactRefs = bundle.artifacts
                .filter { $0.stageID == stage.stageID }
                .map(artifactReference)
                .sorted(by: artifactReferenceSortOrder)
            let artifactIssues = bundle.artifacts
                .filter { $0.stageID == stage.stageID }
                .compactMap(artifactIssue)
                .sorted { $0.path < $1.path }
            let diagnostics = stage.diagnostics.map(reportDiagnostic)
            return XcircuiteGeneratedLayoutFailureLadderReport.StageNode(
                stageID: stage.stageID,
                family: request.expectedStageFamilies[stage.stageID] ?? stageClassifier.family(for: stage),
                order: offset,
                status: stage.status,
                isFirstFailure: false,
                isAffectedDownstream: false,
                gates: stage.gates.map(gateNode),
                artifactRefs: artifactRefs,
                artifactIssues: artifactIssues,
                diagnostics: diagnostics,
                attempts: stage.attempts.map(attempt)
            )
        }
    }

    private func markFailurePath(
        _ stageNodes: [XcircuiteGeneratedLayoutFailureLadderReport.StageNode],
        firstFailureOrder: Int
    ) -> [XcircuiteGeneratedLayoutFailureLadderReport.StageNode] {
        stageNodes.map { node in
            var marked = node
            marked.isFirstFailure = node.order == firstFailureOrder
            marked.isAffectedDownstream = node.order > firstFailureOrder
                && (node.status == .blocked || node.status == .skipped || node.status == .failed)
            return marked
        }
    }

    private func makeReport(
        request: XcircuiteGeneratedLayoutFailureLadderRequest,
        ledger: FlowRunLedger,
        bundle: FlowRunReviewBundle,
        stageNodes: [XcircuiteGeneratedLayoutFailureLadderReport.StageNode],
        reportArtifact: FlowArtifactBinding?
    ) -> XcircuiteGeneratedLayoutFailureLadderReport {
        let firstFailure = stageNodes.first(where: \.isFirstFailure)
        let affectedDownstreamStageIDs = stageNodes
            .filter(\.isAffectedDownstream)
            .map(\.stageID)
        let artifactIssueCount = stageNodes.reduce(0) { $0 + $1.artifactIssues.count }
        let diagnosticCount = stageNodes.reduce(0) { partial, stage in
            partial + stage.diagnostics.count + stage.gates.reduce(0) { $0 + $1.diagnostics.count }
        }
        return XcircuiteGeneratedLayoutFailureLadderReport(
            ladderID: request.ladderID,
            runID: request.runID,
            runStatus: ledger.runManifest.status,
            summary: XcircuiteGeneratedLayoutFailureLadderReport.Summary(
                stageCount: stageNodes.count,
                failingStageCount: stageNodes.filter { $0.status == .failed }.count,
                blockedStageCount: stageNodes.filter { $0.status == .blocked }.count,
                skippedStageCount: stageNodes.filter { $0.status == .skipped }.count,
                artifactIssueCount: artifactIssueCount,
                diagnosticCount: diagnosticCount,
                firstFailingStageID: firstFailure?.stageID,
                firstFailingGateID: firstFailure?.gates.first(where: isFailingGate)?.gateID,
                firstFailingFamily: firstFailure?.family,
                affectedDownstreamStageIDs: affectedDownstreamStageIDs,
                reviewItemCount: bundle.reviewItems.count,
                approvalCount: bundle.approvals.count
            ),
            stageNodes: stageNodes,
            reportArtifact: reportArtifact
        )
    }

    private func isFailureNode(_ node: XcircuiteGeneratedLayoutFailureLadderReport.StageNode) -> Bool {
        node.status == .failed
            || node.status == .blocked
            || node.gates.contains(where: isFailingGate)
            || !node.artifactIssues.isEmpty
    }

    private func isFailingGate(_ gate: XcircuiteGeneratedLayoutFailureLadderReport.GateNode) -> Bool {
        gate.status == .failed || gate.status == .incomplete
    }

    private func gateNode(_ gate: FlowGateResult) -> XcircuiteGeneratedLayoutFailureLadderReport.GateNode {
        XcircuiteGeneratedLayoutFailureLadderReport.GateNode(
            gateID: gate.gateID,
            status: gate.status,
            diagnostics: gate.diagnostics.map(reportDiagnostic)
        )
    }

    private func artifactReference(
        _ artifact: FlowRunReviewArtifact
    ) -> XcircuiteGeneratedLayoutFailureLadderReport.ArtifactSnapshot {
        XcircuiteGeneratedLayoutFailureLadderReport.ArtifactSnapshot(
            role: artifact.purpose.rawValue,
            artifactID: artifact.binding.logicalID,
            stageID: artifact.stageID,
            path: artifact.binding.availabilityDescription,
            kind: artifact.binding.kind.rawValue,
            format: artifact.binding.format.rawValue,
            sha256: artifact.reference.digest.hexadecimalValue,
            byteCount: Int64(exactly: artifact.reference.byteCount),
            integrityStatus: artifact.integrity?.status.rawValue,
            integrityMessage: artifact.integrity?.message
        )
    }

    private func artifactIssue(
        _ artifact: FlowRunReviewArtifact
    ) -> XcircuiteGeneratedLayoutFailureLadderReport.ArtifactIssue? {
        guard let integrity = artifact.integrity, integrity.status != .verified else {
            return nil
        }
        return XcircuiteGeneratedLayoutFailureLadderReport.ArtifactIssue(
            artifactID: artifact.binding.logicalID,
            path: artifact.binding.availabilityDescription,
            status: integrity.status.rawValue,
            message: integrity.message
        )
    }

    private func attempt(
        _ attempt: FlowStageAttemptRecord
    ) -> XcircuiteGeneratedLayoutFailureLadderReport.Attempt {
        XcircuiteGeneratedLayoutFailureLadderReport.Attempt(
            attemptIndex: attempt.attemptIndex,
            maxAttempts: attempt.maxAttempts,
            status: attempt.status,
            diagnosticCodes: attempt.diagnosticCodes,
            shouldRetry: attempt.retryDecision.shouldRetry,
            retryReason: attempt.retryDecision.reason,
            matchedDiagnosticCodes: attempt.retryDecision.matchedDiagnosticCodes
        )
    }

    private func reportDiagnostic(_ diagnostic: FlowDiagnostic) -> XcircuiteGeneratedLayoutFailureLadderReport.Diagnostic {
        XcircuiteGeneratedLayoutFailureLadderReport.Diagnostic(
            severity: diagnostic.severity,
            code: diagnostic.code,
            message: diagnostic.message
        )
    }

    private func reportProjectRelativePath(runID: String, ladderID: String) -> String {
        "\(XcircuiteWorkspaceLayout.directoryName)/runs/\(runID)/reports/generated-layout-failure-ladder-\(ladderID).json"
    }

    private func artifactReferenceSortOrder(
        _ left: XcircuiteGeneratedLayoutFailureLadderReport.ArtifactSnapshot,
        _ right: XcircuiteGeneratedLayoutFailureLadderReport.ArtifactSnapshot
    ) -> Bool {
        if left.role != right.role {
            return left.role < right.role
        }
        if left.artifactID != right.artifactID {
            return (left.artifactID ?? "") < (right.artifactID ?? "")
        }
        return left.path < right.path
    }
}
import CircuiteFoundation
