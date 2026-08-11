import DesignFlowKernel

public struct XcircuiteCandidateVerificationContextValidator: Sendable {
    public init() {}

    public func validate(
        _ context: XcircuiteCandidateVerificationContext
    ) throws(XcircuiteCandidateVerificationContextValidationError) {
        guard context.schemaVersion == XcircuiteCandidateVerificationContext.currentSchemaVersion else {
            throw .unsupportedSchemaVersion(context.schemaVersion)
        }
        try validateIdentifier(context.runID, field: "runID", kind: .runID)
        try validateIdentifier(context.stageID, field: "stageID", kind: .stageID)
        try validateIdentifier(
            context.canonicalResultLogicalID,
            field: "canonicalResultLogicalID",
            kind: .artifactID
        )
        try validateIdentifier(
            context.attestationLogicalID,
            field: "attestationLogicalID",
            kind: .artifactID
        )
        guard context.canonicalResultLogicalID != context.attestationLogicalID else {
            throw .outputLogicalIDsCollide(context.attestationLogicalID)
        }
        guard !context.evidenceType.isEmpty else {
            throw .emptyEvidenceType
        }
        guard !context.inputDeclarations.isEmpty else {
            throw .emptyInputDeclarations
        }
        guard context.maximumArtifactByteCount > 0 else {
            throw .zeroArtifactBudget
        }

        var declarations = Set<XcircuiteCandidateVerificationInputDeclaration>()
        var artifactIDs = Set<String>()
        var totalByteCount: UInt64 = 0
        for declaration in context.inputDeclarations {
            guard declarations.insert(declaration).inserted else {
                throw .duplicateInputDeclaration
            }
            switch declaration {
            case .artifact(let artifact):
                let artifactID = artifact.id.description
                guard artifactIDs.insert(artifactID).inserted else {
                    throw .duplicateInputArtifact(artifactID)
                }
                let addition = totalByteCount.addingReportingOverflow(
                    artifact.byteCount
                )
                guard !addition.overflow else {
                    throw .artifactBudgetOverflow
                }
                totalByteCount = addition.partialValue
            case .stageArtifact(let selector):
                try validateIdentifier(
                    selector.stageID,
                    field: "inputDeclarations.stageArtifact.stageID",
                    kind: .stageID
                )
                guard selector.stageID != context.stageID else {
                    throw .stageArtifactReferencesCurrentStage(selector.stageID)
                }
                guard let artifactID = selector.artifactID else {
                    throw .stageArtifactMissingArtifactID(selector.stageID)
                }
                try validateIdentifier(
                    artifactID,
                    field: "inputDeclarations.stageArtifact.artifactID",
                    kind: .artifactID
                )
                do {
                    try XcircuiteStageArtifactBindingSelector()
                        .validate(selector)
                } catch let error {
                    throw .stageArtifactSelectorInvalid(error)
                }
            }
        }
        guard totalByteCount <= context.maximumArtifactByteCount else {
            throw .artifactBudgetExceeded(
                actual: totalByteCount,
                maximum: context.maximumArtifactByteCount
            )
        }
    }

    private func validateIdentifier(
        _ value: String,
        field: String,
        kind: FlowIdentifierKind
    ) throws(XcircuiteCandidateVerificationContextValidationError) {
        do {
            try FlowIdentifierValidator().validate(value, kind: kind)
        } catch {
            throw .invalidIdentifier(field: field, value: value)
        }
    }
}
