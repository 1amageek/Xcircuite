import CircuiteFoundation

public struct XcircuiteCandidatePlanValidator: Sendable {
    private let operationRegistry: XcircuiteOperationRegistry

    public init(operationRegistry: XcircuiteOperationRegistry) {
        self.operationRegistry = operationRegistry
    }

    public func validate(
        _ plan: XcircuiteCandidatePlan
    ) throws(XcircuiteCandidatePlanValidationError) {
        guard plan.schemaVersion == XcircuiteCandidatePlan.currentSchemaVersion else {
            throw .unsupportedSchemaVersion(plan.schemaVersion)
        }
        for (field, value) in [
            ("planID", plan.planID),
            ("problemID", plan.problemID),
            ("runID", plan.runID),
            ("operation.domainID", plan.operationKey.domainID),
            ("operation.operationID", plan.operationKey.operationID),
            ("handlerVersion", plan.handlerVersion),
            ("inputSchemaID", plan.inputSchemaID),
        ] where value.isEmpty {
            throw .emptyIdentity(field: field)
        }
        for (field, digest) in [
            ("dependencyRootDigest", plan.editScope.dependencyRootDigest),
            ("semanticGraphDigest", plan.editScope.semanticGraphDigest),
            ("resolutionEvidenceDigest", plan.editScope.resolutionEvidenceDigest),
        ] where digest.algorithm != .sha256 {
            throw .invalidDigest(field: field)
        }
        guard plan.sourceReferences.contains(plan.sourceProblemRef) else {
            throw .missingSourceProblemReference
        }
        let mutationInputArtifactID = plan.mutationInputArtifact.reference.id.description
        guard plan.sourceReferences.contains(where: {
            $0.artifactID == mutationInputArtifactID
        }) else {
            throw .missingMutationInputReference
        }
        guard plan.sourceReferences.contains(where: {
            $0.artifactID == mutationInputArtifactID
                && $0.kind == plan.inputSchemaID
        }) else {
            throw .mutationInputReferenceSchemaMismatch(
                artifactID: mutationInputArtifactID,
                expectedSchemaID: plan.inputSchemaID
            )
        }
        guard plan.mutationInputArtifact.reference.byteCount
            <= plan.editScope.budget.maximumPayloadByteCount else {
            throw .mutationInputExceedsBudget(
                actual: plan.mutationInputArtifact.reference.byteCount,
                maximum: plan.editScope.budget.maximumPayloadByteCount
            )
        }

        var requirementIDs = Set<String>()
        for requirement in plan.verificationRequirements {
            guard !requirement.requirementID.isEmpty,
                  !requirement.requiredEvidenceType.isEmpty else {
                throw .invalidVerificationRequirement(requirement.requirementID)
            }
            guard requirementIDs.insert(requirement.requirementID).inserted else {
                throw .duplicateVerificationRequirement(requirement.requirementID)
            }
            switch requirement.kind {
            case .flowStage:
                guard let stageID = requirement.stageID, !stageID.isEmpty,
                      let canonicalResultLogicalID
                        = requirement.canonicalResultLogicalID,
                      !canonicalResultLogicalID.isEmpty,
                      let attestationLogicalID = requirement.attestationLogicalID,
                      !attestationLogicalID.isEmpty,
                      canonicalResultLogicalID != attestationLogicalID else {
                    throw .invalidVerificationRequirement(requirement.requirementID)
                }
            case .review, .approval, .qualification, .retention:
                guard requirement.stageID == nil,
                      requirement.canonicalResultLogicalID == nil,
                      requirement.attestationLogicalID == nil else {
                    throw .invalidVerificationRequirement(requirement.requirementID)
                }
            }
        }

        guard let registration = operationRegistry.registration(for: plan.operationKey) else {
            throw .operationNotRegistered(plan.operationKey)
        }
        guard operationRegistry.isCandidateMutationExecutable(plan.operationKey) else {
            throw .operationNotExecutable(plan.operationKey)
        }
        guard registration.handlerVersion == plan.handlerVersion else {
            throw .handlerVersionMismatch(
                expected: registration.handlerVersion,
                actual: plan.handlerVersion
            )
        }

        let inputSchemaID: String
        let requiredVerification: [XcircuiteVerificationRequirement]
        switch registration.kind {
        case .mutation:
            guard let mutation = operationRegistry.mutationRegistration(
                for: plan.operationKey
            ) else {
                throw .operationNotExecutable(plan.operationKey)
            }
            inputSchemaID = mutation.inputSchemaID
            requiredVerification = mutation.requiredVerification
        case .stageThenImport:
            guard let stageThenImport = operationRegistry.stageThenImportRegistration(
                for: plan.operationKey
            ) else {
                throw .operationNotExecutable(plan.operationKey)
            }
            inputSchemaID = stageThenImport.inputSchemaID
            requiredVerification = stageThenImport.requiredVerification
        case .stage, .policy:
            throw .operationNotExecutable(plan.operationKey)
        }
        guard inputSchemaID == plan.inputSchemaID else {
            throw .inputSchemaMismatch(
                expected: inputSchemaID,
                actual: plan.inputSchemaID
            )
        }
        guard Set(requiredVerification) == Set(plan.verificationRequirements) else {
            throw .verificationRequirementsMismatch
        }
    }
}
