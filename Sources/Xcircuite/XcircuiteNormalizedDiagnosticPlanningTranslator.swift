import Foundation

public struct XcircuiteNormalizedDiagnosticPlanningTranslator:
    XcircuitePlanningProblemTranslating,
    Sendable
{
    public let source: XcircuitePlanningProblemSource
    public let family: String
    public let supportedDiagnosticKinds: Set<String>

    public init(
        source: XcircuitePlanningProblemSource,
        family: String,
        supportedDiagnosticKinds: Set<String>
    ) {
        self.source = source
        self.family = family
        self.supportedDiagnosticKinds = supportedDiagnosticKinds
    }

    public func translate(
        _ context: XcircuitePlanningTranslationContext
    ) async throws -> XcircuitePlanningProblemDraft {
        guard let summaryArtifact = context.summaryArtifact else {
            throw XcircuiteNormalizedDiagnosticPlanningTranslatorError
                .missingExactSummaryArtifact
        }
        let artifact = try JSONDecoder().decode(
            XcircuitePlanningDiagnosticArtifact.self,
            from: context.summaryData
        )
        try validate(artifact)

        let diagnosticSourceRefID = "typed-diagnostic-artifact"
        let diagnosticIDs = artifact.diagnostics.map(\.diagnosticID).sorted()
        let diagnosticReference = XcircuitePlanningReference(
            refID: diagnosticSourceRefID,
            kind: source.rawValue,
            path: context.summaryPath,
            artifactID: summaryArtifact.reference.id.description,
            metadata: [
                "diagnosticFamily": .text(family),
                "diagnosticIDs": .textList(diagnosticIDs),
            ]
        )
        let inputReferences = artifact.candidateInputReferences.sorted {
            $0.refID < $1.refID
        }
        let diagnostics = artifact.diagnostics.sorted {
            $0.diagnosticID < $1.diagnosticID
        }
        let objectives = diagnostics.map { diagnostic in
            XcircuitePlanningObjective(
                objectiveID: "objective-\(diagnostic.diagnosticID)",
                kind: diagnostic.objectiveKind,
                domain: family,
                priority: riskSeverity(for: diagnostic.severity),
                sourceRefIDs: [diagnosticSourceRefID]
                    + diagnostic.inputReferenceIDs.sorted(),
                target: diagnostic.target,
                currentValue: diagnostic.currentValue,
                requiredValue: diagnostic.requiredValue,
                unit: diagnostic.unit,
                description: diagnostic.summary,
                evidence: [
                    "diagnosticID": .text(diagnostic.diagnosticID),
                    "diagnosticCode": .text(diagnostic.code),
                    "diagnosticKind": .text(diagnostic.kind),
                    "sourceObjectIDs": .textList(
                        diagnostic.sourceObjectIDs.sorted()
                    ),
                    "symbolicGoalAtoms": .textList([
                        "resolved-\(diagnostic.diagnosticID)",
                    ]),
                ],
                suggestedActions: []
            )
        }
        let constraints = diagnostics.flatMap { diagnostic in
            let exactSourceRefs = [diagnosticSourceRefID]
                + diagnostic.inputReferenceIDs.sorted()
            let declared = diagnostic.constraints.map { constraint in
                XcircuitePlanningConstraint(
                    constraintID: constraint.constraintID,
                    kind: constraint.kind,
                    severity: constraint.severity,
                    description: constraint.description,
                    sourceRefIDs: exactSourceRefs,
                    evidence: [
                        "diagnosticID": .text(diagnostic.diagnosticID),
                    ]
                )
            }
            return declared + [
                XcircuitePlanningConstraint(
                    constraintID: "preserve-source-\(diagnostic.diagnosticID)",
                    kind: "diagnostic-source-preservation",
                    severity: "required",
                    description: "The candidate must retain exact source lineage while resolving the diagnostic.",
                    sourceRefIDs: exactSourceRefs,
                    evidence: [
                        "diagnosticID": .text(diagnostic.diagnosticID),
                    ]
                ),
            ]
        }
        let risks = diagnostics.map { diagnostic in
            let severity = riskSeverity(for: diagnostic.severity)
            return XcircuitePlanningRiskClassification(
                riskID: "risk-\(diagnostic.diagnosticID)",
                category: family,
                severity: severity,
                scope: diagnostic.target,
                description: diagnostic.summary,
                affectedObjectiveIDs: ["objective-\(diagnostic.diagnosticID)"],
                affectedActionIDs: [],
                requiredApprovals: severity == "high" || severity == "critical"
                    ? ["human-review"]
                    : [],
                mitigationActions: [],
                evidence: [
                    "diagnosticID": .text(diagnostic.diagnosticID),
                    "diagnosticCode": .text(diagnostic.code),
                ]
            )
        }
        let problemID = "\(context.request.runID)-\(family)-planning-problem"
        try validateIdentifier(problemID, field: "problemID")
        let problem = XcircuiteCircuitPlanningProblem(
            problemID: problemID,
            runID: context.request.runID,
            sourceRefs: [diagnosticReference],
            initialStateRefs: inputReferences,
            riskClassifications: risks,
            objectives: objectives,
            constraints: constraints,
            actionDomainRefs: [],
            candidateActions: [],
            costModel: XcircuitePlanningCostModel(
                strategy: "minimize-diagnostic-risk",
                terms: [
                    XcircuitePlanningCostTerm(
                        termID: "unresolved-diagnostics",
                        weight: 1,
                        direction: "minimize",
                        description: "Minimize unresolved typed diagnostics."
                    ),
                ]
            ),
            verificationGates: artifact.verificationGates.sorted {
                $0.gateID < $1.gateID
            },
            resumeContract: XcircuitePlanningResumeContract(
                mode: "exact-artifact-lineage",
                requiredArtifacts: [summaryArtifact.reference.id.description],
                blockedStates: ["missing-source-artifact", "unsupported-diagnostic"]
            )
        )
        return XcircuitePlanningProblemDraft(problem: problem)
    }

    private func validate(
        _ artifact: XcircuitePlanningDiagnosticArtifact
    ) throws(XcircuiteNormalizedDiagnosticPlanningTranslatorError) {
        guard artifact.schemaVersion
            == XcircuitePlanningDiagnosticArtifact.currentSchemaVersion else {
            throw .unsupportedSchemaVersion(artifact.schemaVersion)
        }
        guard artifact.family == family else {
            throw .familyMismatch(expected: family, actual: artifact.family)
        }
        guard !artifact.diagnostics.isEmpty else { throw .emptyDiagnostics }
        var diagnosticIDs = Set<String>()
        var constraintIDs = Set<String>()
        let validSeverities = Set(["info", "warning", "error", "critical"])
        for diagnostic in artifact.diagnostics {
            guard diagnosticIDs.insert(diagnostic.diagnosticID).inserted else {
                throw .duplicateDiagnosticID(diagnostic.diagnosticID)
            }
            try validateIdentifier(
                diagnostic.diagnosticID,
                field: "diagnosticID"
            )
            try validateIdentifier(
                "objective-\(diagnostic.diagnosticID)",
                field: "objectiveID"
            )
            try validateIdentifier(
                "risk-\(diagnostic.diagnosticID)",
                field: "riskID"
            )
            let preservationConstraintID = "preserve-source-\(diagnostic.diagnosticID)"
            try validateIdentifier(
                preservationConstraintID,
                field: "constraintID"
            )
            guard constraintIDs.insert(preservationConstraintID).inserted else {
                throw .duplicateConstraintID(preservationConstraintID)
            }
            guard supportedDiagnosticKinds.contains(diagnostic.kind) else {
                throw .unsupportedDiagnosticKind(
                    family: family,
                    diagnosticID: diagnostic.diagnosticID,
                    kind: diagnostic.kind
                )
            }
            guard validSeverities.contains(diagnostic.severity) else {
                throw .invalidDiagnosticSeverity(
                    diagnosticID: diagnostic.diagnosticID,
                    severity: diagnostic.severity
                )
            }
            var diagnosticInputReferenceIDs = Set<String>()
            for referenceID in diagnostic.inputReferenceIDs {
                guard diagnosticInputReferenceIDs.insert(referenceID).inserted else {
                    throw .duplicateDiagnosticInputReference(
                        diagnosticID: diagnostic.diagnosticID,
                        referenceID: referenceID
                    )
                }
            }
            for constraint in diagnostic.constraints {
                try validateIdentifier(
                    constraint.constraintID,
                    field: "constraintID"
                )
                guard constraintIDs.insert(constraint.constraintID).inserted else {
                    throw .duplicateConstraintID(constraint.constraintID)
                }
            }
        }
        var inputReferenceIDs = Set<String>()
        for reference in artifact.candidateInputReferences {
            try validateIdentifier(reference.refID, field: "inputReferenceID")
            guard reference.refID != "typed-diagnostic-artifact" else {
                throw .reservedInputReference(reference.refID)
            }
            guard inputReferenceIDs.insert(reference.refID).inserted else {
                throw .duplicateInputReference(reference.refID)
            }
            guard reference.artifactID?.isEmpty == false else {
                throw .inputReferenceMissingArtifactIdentity(reference.refID)
            }
        }
        for diagnostic in artifact.diagnostics {
            for referenceID in diagnostic.inputReferenceIDs
                where !inputReferenceIDs.contains(referenceID) {
                throw .unknownInputReference(
                    diagnosticID: diagnostic.diagnosticID,
                    referenceID: referenceID
                )
            }
        }
        guard !artifact.verificationGates.isEmpty else {
            throw .emptyVerificationGates
        }
        var verificationGateIDs = Set<String>()
        for gate in artifact.verificationGates {
            try validateIdentifier(gate.gateID, field: "verificationGateID")
            guard verificationGateIDs.insert(gate.gateID).inserted else {
                throw .duplicateVerificationGate(gate.gateID)
            }
        }
    }

    private func validateIdentifier(
        _ value: String,
        field: String
    ) throws(XcircuiteNormalizedDiagnosticPlanningTranslatorError) {
        let allowed = CharacterSet(
            charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"
        )
        let isValid = !value.isEmpty
            && value.count <= 128
            && value != "."
            && value != ".."
            && value.unicodeScalars.allSatisfy { allowed.contains($0) }
        guard isValid else {
            throw .invalidIdentifier(field: field, value: value)
        }
    }

    private func riskSeverity(for diagnosticSeverity: String) -> String {
        switch diagnosticSeverity {
        case "info": "low"
        case "warning": "medium"
        case "error": "high"
        case "critical": "critical"
        default: "critical"
        }
    }
}
