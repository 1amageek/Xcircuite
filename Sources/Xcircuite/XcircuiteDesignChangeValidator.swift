import CircuiteFoundation

public struct XcircuiteDesignChangeValidator: Sendable {
    private let operationRegistry: XcircuiteOperationRegistry

    public init(operationRegistry: XcircuiteOperationRegistry) {
        self.operationRegistry = operationRegistry
    }

    public func validate(
        _ change: XcircuiteDesignChange
    ) throws(XcircuiteDesignChangeValidationError) {
        guard change.schemaVersion == XcircuiteDesignChange.currentSchemaVersion else {
            throw .unsupportedSchemaVersion(change.schemaVersion)
        }
        for (field, value) in [
            ("changeID", change.changeID),
            ("runID", change.runID),
            ("author.identifier", change.author.identifier),
            ("operation.domainID", change.operationKey.domainID),
            ("operation.operationID", change.operationKey.operationID),
            ("handlerVersion", change.handlerVersion),
            ("inputSchemaID", change.inputSchemaID),
        ] where value.isEmpty {
            throw .emptyIdentity(field: field)
        }
        for (field, digest) in [
            ("dependencyRootDigest", change.editScope.dependencyRootDigest),
            ("semanticGraphDigest", change.editScope.semanticGraphDigest),
            ("resolutionEvidenceDigest", change.editScope.resolutionEvidenceDigest),
        ] where digest.algorithm != .sha256 {
            throw .invalidDigest(field: field)
        }
        guard change.mutationInputArtifact.reference.byteCount
            <= change.editScope.budget.maximumPayloadByteCount else {
            throw .mutationInputExceedsBudget(
                actual: change.mutationInputArtifact.reference.byteCount,
                maximum: change.editScope.budget.maximumPayloadByteCount
            )
        }

        var requirementIDs = Set<String>()
        for requirement in change.verificationRequirements {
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

        guard let registration = operationRegistry.registration(for: change.operationKey) else {
            throw .operationNotRegistered(change.operationKey)
        }
        guard operationRegistry.isCandidateMutationExecutable(change.operationKey) else {
            throw .operationNotExecutable(change.operationKey)
        }
        guard registration.handlerVersion == change.handlerVersion else {
            throw .handlerVersionMismatch(
                expected: registration.handlerVersion,
                actual: change.handlerVersion
            )
        }

        let inputSchemaID: String
        let requiredVerification: [XcircuiteVerificationRequirement]
        switch registration.kind {
        case .mutation:
            guard let mutation = operationRegistry.mutationRegistration(
                for: change.operationKey
            ) else {
                throw .operationNotExecutable(change.operationKey)
            }
            inputSchemaID = mutation.inputSchemaID
            requiredVerification = mutation.requiredVerification
        case .stageThenImport:
            guard let stageThenImport = operationRegistry.stageThenImportRegistration(
                for: change.operationKey
            ) else {
                throw .operationNotExecutable(change.operationKey)
            }
            inputSchemaID = stageThenImport.inputSchemaID
            requiredVerification = stageThenImport.requiredVerification
        case .stage:
            throw .operationNotExecutable(change.operationKey)
        }
        guard inputSchemaID == change.inputSchemaID else {
            throw .inputSchemaMismatch(
                expected: inputSchemaID,
                actual: change.inputSchemaID
            )
        }
        let required = Set(requiredVerification)
        let supplied = Set(change.verificationRequirements)
        guard required == supplied else {
            throw .verificationRequirementsMismatch(
                missing: required.subtracting(supplied).map(\.requirementID).sorted(),
                unexpected: supplied.subtracting(required).map(\.requirementID).sorted()
            )
        }
    }
}
