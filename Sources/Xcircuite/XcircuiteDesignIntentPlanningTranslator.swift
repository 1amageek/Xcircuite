import Foundation

public struct XcircuiteDesignIntentPlanningTranslator:
    XcircuitePlanningProblemTranslating,
    Sendable
{
    public let source = XcircuitePlanningProblemSource.initialDesignIntent

    public init() {}

    public func translate(
        _ context: XcircuitePlanningTranslationContext
    ) async throws -> XcircuitePlanningProblemDraft {
        guard let summaryArtifact = context.summaryArtifact else {
            throw XcircuiteDesignIntentPlanningTranslatorError
                .missingExactIntentArtifact
        }
        let artifact = try JSONDecoder().decode(
            XcircuiteDesignIntentArtifact.self,
            from: context.summaryData
        )
        try validate(artifact)

        let intentReferenceID = "initial-design-intent-artifact"
        let intentReference = XcircuitePlanningReference(
            refID: intentReferenceID,
            kind: source.rawValue,
            path: context.summaryPath,
            artifactID: summaryArtifact.reference.id.description,
            metadata: [
                "intentID": .text(artifact.intentID),
            ]
        )
        let objectives = artifact.objectives.map { objective in
            var value = objective
            value.sourceRefIDs = Array(
                Set(objective.sourceRefIDs + [intentReferenceID])
            ).sorted()
            value.suggestedActions = []
            return value
        }
        let constraints = artifact.constraints.map { constraint in
            var value = constraint
            value.sourceRefIDs = Array(
                Set(constraint.sourceRefIDs + [intentReferenceID])
            ).sorted()
            return value
        }
        let problemID = "\(context.request.runID)-initial-design-problem"
        try validateIdentifier(problemID, field: "problemID")
        let problem = XcircuiteCircuitPlanningProblem(
            problemID: problemID,
            runID: context.request.runID,
            sourceRefs: ([intentReference] + artifact.sourceReferences).sorted {
                $0.refID < $1.refID
            },
            initialStateRefs: artifact.initialStateReferences.sorted {
                $0.refID < $1.refID
            },
            assumptions: artifact.assumptions,
            riskClassifications: artifact.riskClassifications.map { risk in
                var value = risk
                value.affectedActionIDs = []
                return value
            },
            objectives: objectives,
            constraints: constraints,
            actionDomainRefs: [],
            candidateActions: [],
            costModel: artifact.costModel,
            verificationGates: artifact.verificationGates.sorted {
                $0.gateID < $1.gateID
            },
            resumeContract: artifact.resumeContract
        )
        return XcircuitePlanningProblemDraft(problem: problem)
    }

    private func validate(
        _ artifact: XcircuiteDesignIntentArtifact
    ) throws(XcircuiteDesignIntentPlanningTranslatorError) {
        guard artifact.schemaVersion
            == XcircuiteDesignIntentArtifact.currentSchemaVersion else {
            throw .unsupportedSchemaVersion(artifact.schemaVersion)
        }
        guard !artifact.intentID.isEmpty else { throw .emptyIntentID }
        guard !artifact.objectives.isEmpty else { throw .emptyObjectives }
        guard !artifact.verificationGates.isEmpty else {
            throw .emptyVerificationGates
        }
        try validateIdentifier(artifact.intentID, field: "intentID")
        var referenceIDs = Set<String>()
        for reference in artifact.sourceReferences
            + artifact.initialStateReferences {
            try validateIdentifier(reference.refID, field: "referenceID")
            guard reference.refID != "initial-design-intent-artifact" else {
                throw .reservedReference(reference.refID)
            }
            guard referenceIDs.insert(reference.refID).inserted else {
                throw .duplicateReference(reference.refID)
            }
            guard reference.artifactID?.isEmpty == false else {
                throw .referenceMissingArtifactIdentity(reference.refID)
            }
        }
        let availableReferenceIDs = referenceIDs.union([
            "initial-design-intent-artifact",
        ])
        var assumptionIDs = Set<String>()
        for assumption in artifact.assumptions {
            try validateIdentifier(assumption.assumptionID, field: "assumptionID")
            guard assumptionIDs.insert(assumption.assumptionID).inserted else {
                throw .duplicateAssumption(assumption.assumptionID)
            }
            try validateSourceReferences(
                assumption.sourceRefIDs,
                ownerID: assumption.assumptionID,
                availableReferenceIDs: availableReferenceIDs
            )
        }
        var objectiveIDs = Set<String>()
        for objective in artifact.objectives {
            try validateIdentifier(objective.objectiveID, field: "objectiveID")
            guard objectiveIDs.insert(objective.objectiveID).inserted else {
                throw .duplicateObjective(objective.objectiveID)
            }
            try validateSourceReferences(
                objective.sourceRefIDs,
                ownerID: objective.objectiveID,
                availableReferenceIDs: availableReferenceIDs
            )
        }
        var constraintIDs = Set<String>()
        for constraint in artifact.constraints {
            try validateIdentifier(constraint.constraintID, field: "constraintID")
            guard constraintIDs.insert(constraint.constraintID).inserted else {
                throw .duplicateConstraint(constraint.constraintID)
            }
            try validateSourceReferences(
                constraint.sourceRefIDs,
                ownerID: constraint.constraintID,
                availableReferenceIDs: availableReferenceIDs
            )
        }
        var riskIDs = Set<String>()
        for risk in artifact.riskClassifications {
            try validateIdentifier(risk.riskID, field: "riskID")
            guard riskIDs.insert(risk.riskID).inserted else {
                throw .duplicateRisk(risk.riskID)
            }
            guard risk.affectedActionIDs.isEmpty else {
                throw .riskContainsExecutableAction(risk.riskID)
            }
            for objectiveID in risk.affectedObjectiveIDs
                where !objectiveIDs.contains(objectiveID) {
                throw .unknownObjectiveReference(
                    riskID: risk.riskID,
                    objectiveID: objectiveID
                )
            }
        }
        var verificationGateIDs = Set<String>()
        for gate in artifact.verificationGates {
            try validateIdentifier(gate.gateID, field: "verificationGateID")
            guard verificationGateIDs.insert(gate.gateID).inserted else {
                throw .duplicateVerificationGate(gate.gateID)
            }
        }
    }

    private func validateSourceReferences(
        _ referenceIDs: [String],
        ownerID: String,
        availableReferenceIDs: Set<String>
    ) throws(XcircuiteDesignIntentPlanningTranslatorError) {
        for referenceID in referenceIDs
            where !availableReferenceIDs.contains(referenceID) {
            throw .unknownSourceReference(
                ownerID: ownerID,
                referenceID: referenceID
            )
        }
    }

    private func validateIdentifier(
        _ value: String,
        field: String
    ) throws(XcircuiteDesignIntentPlanningTranslatorError) {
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
}
