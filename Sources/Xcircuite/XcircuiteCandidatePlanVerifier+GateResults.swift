import Foundation
import CircuiteFoundation
import DesignFlowKernel

extension XcircuiteCandidatePlanVerifier {
    func makeGateResults(
        plan: XcircuitePlanningCandidateDraft,
        stepResults: [XcircuitePlanVerificationStepResult],
        riskReviews: [XcircuitePlanRiskReview],
        artifactBindings: [FlowArtifactBinding],
        projectRoot: URL?
    ) async -> [XcircuitePlanVerificationGateResult] {
        let specifications = gateSpecifications(
            plan: plan,
            stepResults: stepResults,
            riskReviews: riskReviews
        )
        var results: [XcircuitePlanVerificationGateResult] = []
        for specification in specifications {
            results.append(await gateResult(
                gateID: specification.gateID,
                required: specification.required,
                sourceStepIDs: stepResults
                    .filter { $0.gateIDs.contains(specification.gateID) }
                    .map(\.stepID),
                stepResults: stepResults,
                riskReviews: riskReviews,
                artifactBindings: artifactBindings,
                projectRoot: projectRoot
            ))
        }
        return results
    }

    func gateSpecifications(
        plan: XcircuitePlanningCandidateDraft,
        stepResults: [XcircuitePlanVerificationStepResult],
        riskReviews: [XcircuitePlanRiskReview]
    ) -> [XcircuitePlanningVerificationGate] {
        var gates = Dictionary(
            uniqueKeysWithValues: plan.verificationGates.map { ($0.gateID, $0) }
        )
        for gateID in stepResults.flatMap(\.gateIDs) where gates[gateID] == nil {
            gates[gateID] = XcircuitePlanningVerificationGate(
                gateID: gateID,
                required: true,
                description: "Step-level verification gate."
            )
        }
        if XcircuiteCandidatePlanRiskReviewer().requiresApprovalGate(riskReviews),
           gates["approval-gate"] == nil {
            gates["approval-gate"] = XcircuitePlanningVerificationGate(
                gateID: "approval-gate",
                required: true,
                description: "Candidate plan risk requires human approval."
            )
        }
        return gates.values.sorted { $0.gateID < $1.gateID }
    }

    func gateResult(
        gateID: String,
        required: Bool,
        sourceStepIDs: [String],
        stepResults: [XcircuitePlanVerificationStepResult],
        riskReviews: [XcircuitePlanRiskReview],
        artifactBindings: [FlowArtifactBinding],
        projectRoot: URL?
    ) async -> XcircuitePlanVerificationGateResult {
        if stepResults.contains(where: {
            $0.status == "blocked" && $0.gateIDs.contains(gateID)
        }) {
            return XcircuitePlanVerificationGateResult(
                gateID: gateID,
                required: required,
                status: "blocked",
                sourceStepIDs: sourceStepIDs,
                diagnostics: [
                    XcircuitePlanVerificationDiagnostic(
                        severity: "error",
                        code: "gate-blocked-by-step",
                        message: "Gate \(gateID) cannot run because at least one source step is blocked.",
                        gateID: gateID
                    ),
                ]
            )
        }

        switch gateID {
        case "artifact-integrity", "schema-validation", "precondition-validation":
            return await artifactIntegrityGateResult(
                gateID: gateID,
                required: required,
                sourceStepIDs: sourceStepIDs,
                artifactBindings: artifactBindings,
                projectRoot: projectRoot
            )
        case "approval-gate":
            return approvalGateResult(
                gateID: gateID,
                required: required,
                sourceStepIDs: sourceStepIDs,
                riskReviews: riskReviews
            )
        default:
            return XcircuitePlanVerificationGateResult(
                gateID: gateID,
                required: required,
                status: "pending",
                sourceStepIDs: sourceStepIDs,
                diagnostics: [
                    XcircuitePlanVerificationDiagnostic(
                        severity: "warning",
                        code: "verification-dispatch-required",
                        message: "Gate \(gateID) requires a schema-v2 candidate verification dispatch result.",
                        gateID: gateID
                    ),
                ]
            )
        }
    }

    func approvalGateResult(
        gateID: String,
        required: Bool,
        sourceStepIDs: [String],
        riskReviews: [XcircuitePlanRiskReview]
    ) -> XcircuitePlanVerificationGateResult {
        let approvalReviews = riskReviews.filter { !$0.requiredApprovals.isEmpty }
        guard !approvalReviews.isEmpty else {
            return XcircuitePlanVerificationGateResult(
                gateID: gateID,
                required: required,
                status: "blocked",
                sourceStepIDs: sourceStepIDs,
                diagnostics: [
                    XcircuitePlanVerificationDiagnostic(
                        severity: "warning",
                        code: "human-approval-required",
                        message: "Human approval is required before this plan can be accepted.",
                        gateID: gateID
                    ),
                ]
            )
        }
        if approvalReviews.contains(where: { $0.status == "approval-rejected" }) {
            return XcircuitePlanVerificationGateResult(
                gateID: gateID,
                required: required,
                status: "failed",
                sourceStepIDs: sourceStepIDs,
                diagnostics: XcircuiteCandidatePlanRiskReviewer()
                    .blockingDiagnostics(from: approvalReviews)
            )
        }
        if approvalReviews.contains(where: { $0.status == "approval-required" }) {
            return XcircuitePlanVerificationGateResult(
                gateID: gateID,
                required: required,
                status: "blocked",
                sourceStepIDs: sourceStepIDs,
                diagnostics: XcircuiteCandidatePlanRiskReviewer()
                    .blockingDiagnostics(from: approvalReviews)
            )
        }
        return XcircuitePlanVerificationGateResult(
            gateID: gateID,
            required: required,
            status: "passed",
            sourceStepIDs: sourceStepIDs,
            diagnostics: [
                XcircuitePlanVerificationDiagnostic(
                    severity: "info",
                    code: "risk-approval-recorded",
                    message: "Required risk approvals are recorded for this candidate plan.",
                    gateID: gateID
                ),
            ]
        )
    }

    func artifactIntegrityGateResult(
        gateID: String,
        required: Bool,
        sourceStepIDs: [String],
        artifactBindings: [FlowArtifactBinding],
        projectRoot: URL?
    ) async -> XcircuitePlanVerificationGateResult {
        guard !artifactBindings.isEmpty else {
            return XcircuitePlanVerificationGateResult(
                gateID: gateID,
                required: required,
                status: "failed",
                sourceStepIDs: sourceStepIDs,
                diagnostics: [
                    XcircuitePlanVerificationDiagnostic(
                        severity: "error",
                        code: "artifact-integrity-no-artifacts",
                        message: "Artifact integrity verification requires at least one artifact reference.",
                        gateID: gateID
                    ),
                ]
            )
        }

        guard let projectRoot, projectRoot.standardizedFileURL == workspaceStore.projectRoot else {
            return XcircuitePlanVerificationGateResult(
                gateID: gateID,
                required: required,
                status: "blocked",
                sourceStepIDs: sourceStepIDs,
                diagnostics: [
                    XcircuitePlanVerificationDiagnostic(
                        severity: "error",
                        code: projectRoot == nil
                            ? "artifact-integrity-project-root-required"
                            : "artifact-integrity-project-root-mismatch",
                        message: "Artifact verification requires the bound workspace project root.",
                        gateID: gateID
                    ),
                ]
            )
        }

        var diagnostics: [XcircuitePlanVerificationDiagnostic] = []
        for artifact in artifactBindings {
            let integrity = await workspaceStore.verifyArtifact(artifact)
            if !integrity.isVerified {
                diagnostics.append(artifactIntegrityDiagnostic(
                    gateID: gateID,
                    artifact: artifact.reference,
                    integrity: integrity
                ))
            }
        }
        return XcircuitePlanVerificationGateResult(
            gateID: gateID,
            required: required,
            status: diagnostics.isEmpty ? "passed" : "failed",
            sourceStepIDs: sourceStepIDs,
            diagnostics: diagnostics
        )
    }

    func artifactIntegrityDiagnostic(
        gateID: String,
        artifact: ArtifactReference,
        integrity: ArtifactIntegrity
    ) -> XcircuitePlanVerificationDiagnostic {
        let status = integrity.flowVerificationStatus
        var messageParts = [
            "Artifact integrity verification failed.",
            "artifactID=\(artifact.id.description)",
            "status=\(status.rawValue)",
            integrity.diagnosticMessage,
        ]
        for issue in integrity.issues {
            if let expectedByteCount = issue.expectedByteCount {
                messageParts.append("expectedByteCount=\(expectedByteCount)")
            }
            if let actualByteCount = issue.actualByteCount {
                messageParts.append("actualByteCount=\(actualByteCount)")
            }
            if let expectedDigest = issue.expectedDigest {
                messageParts.append("expectedDigest=\(expectedDigest.hexadecimalValue)")
            }
            if let actualDigest = issue.actualDigest {
                messageParts.append("actualDigest=\(actualDigest.hexadecimalValue)")
            }
        }
        return XcircuitePlanVerificationDiagnostic(
            severity: "error",
            code: artifactIntegrityDiagnosticCode(for: status),
            message: messageParts.joined(separator: " "),
            gateID: gateID
        )
    }

    func artifactIntegrityDiagnosticCode(
        for status: FlowArtifactVerificationStatus
    ) -> String {
        switch status {
        case .verified: "artifact-integrity-verified"
        case .missingArtifact: "artifact-integrity-missing-artifact"
        case .missingDigest: "artifact-integrity-missing-digest"
        case .missingByteCount: "artifact-integrity-missing-byte-count"
        case .invalidDigest: "artifact-integrity-invalid-digest"
        case .invalidByteCount: "artifact-integrity-invalid-byte-count"
        case .byteCountMismatch: "artifact-integrity-byte-count-mismatch"
        case .sha256Mismatch: "artifact-integrity-sha256-mismatch"
        case .invalidPath: "artifact-integrity-invalid-path"
        case .unreadableArtifact: "artifact-integrity-unreadable-artifact"
        }
    }
}
