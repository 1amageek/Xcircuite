import DesignFlowKernel

public struct XcircuiteOperationRegistry: Sendable {
    public let registrations: [XcircuiteOperationRegistration]
    public let stageRegistrations: [XcircuiteFlowStageRegistration]
    public let mutationRegistrations: [XcircuiteMutationRegistration]
    public let stageThenImportRegistrations: [XcircuiteStageThenImportRegistration]
    public let behavioralEvidence: [XcircuiteVerifiedOperationBehavioralEvidence]
    public let productionQualifications: [XcircuiteVerifiedOperationProductionQualification]
    public let blockers: [XcircuiteOperationBlocker]

    private let registrationsByKey: [XcircuiteOperationKey: XcircuiteOperationRegistration]
    private let stageRegistrationsByKey: [XcircuiteOperationKey: XcircuiteFlowStageRegistration]
    private let mutationRegistrationsByKey: [XcircuiteOperationKey: XcircuiteMutationRegistration]
    private let stageThenImportRegistrationsByKey: [XcircuiteOperationKey: XcircuiteStageThenImportRegistration]
    private let behavioralEvidenceByKey: [
        XcircuiteOperationKey: XcircuiteVerifiedOperationBehavioralEvidence
    ]
    private let productionQualificationsByKey: [
        XcircuiteOperationKey: XcircuiteVerifiedOperationProductionQualification
    ]
    private let blockersByKey: [XcircuiteOperationKey: XcircuiteOperationBlocker]

    public init() {
        registrations = []
        stageRegistrations = []
        mutationRegistrations = []
        stageThenImportRegistrations = []
        behavioralEvidence = []
        productionQualifications = []
        blockers = []
        registrationsByKey = [:]
        stageRegistrationsByKey = [:]
        mutationRegistrationsByKey = [:]
        stageThenImportRegistrationsByKey = [:]
        behavioralEvidenceByKey = [:]
        productionQualificationsByKey = [:]
        blockersByKey = [:]
    }

    public init(
        registrations: [XcircuiteOperationRegistration],
        stageRegistrations: [XcircuiteFlowStageRegistration] = [],
        mutationRegistrations: [XcircuiteMutationRegistration] = [],
        stageThenImportRegistrations: [XcircuiteStageThenImportRegistration] = [],
        behavioralEvidence: [XcircuiteVerifiedOperationBehavioralEvidence] = [],
        productionQualifications: [XcircuiteVerifiedOperationProductionQualification] = [],
        blockers: [XcircuiteOperationBlocker] = []
    ) throws {
        let orderedStages = stageRegistrations.sorted {
            $0.registration.key < $1.registration.key
        }
        var stagesByKey: [XcircuiteOperationKey: XcircuiteFlowStageRegistration] = [:]
        for stage in orderedStages {
            guard stagesByKey.updateValue(stage, forKey: stage.registration.key) == nil else {
                throw XcircuiteOperationRegistryError.duplicateStageFactory(
                    stage.registration.key
                )
            }
        }
        let orderedMutations = mutationRegistrations.sorted {
            $0.registration.key < $1.registration.key
        }
        var mutationsByKey: [XcircuiteOperationKey: XcircuiteMutationRegistration] = [:]
        for mutation in orderedMutations {
            guard !mutation.inputSchemaID.isEmpty else {
                throw XcircuiteOperationRegistryError.invalidInputSchemaID(
                    mutation.inputSchemaID
                )
            }
            guard !mutation.targetFacetIDs.isEmpty else {
                throw XcircuiteOperationRegistryError.missingTargetFacet(
                    mutation.registration.key
                )
            }
            try Self.validateVerificationRequirements(
                mutation.requiredVerification,
                operationKey: mutation.registration.key
            )
            guard mutationsByKey.updateValue(
                mutation,
                forKey: mutation.registration.key
            ) == nil else {
                throw XcircuiteOperationRegistryError.duplicateMutationHandler(
                    mutation.registration.key
                )
            }
        }
        let orderedStageThenImports = stageThenImportRegistrations.sorted {
            $0.registration.key < $1.registration.key
        }
        var stageThenImportsByKey: [
            XcircuiteOperationKey: XcircuiteStageThenImportRegistration
        ] = [:]
        for stageThenImport in orderedStageThenImports {
            guard !stageThenImport.inputSchemaID.isEmpty else {
                throw XcircuiteOperationRegistryError.invalidInputSchemaID(
                    stageThenImport.inputSchemaID
                )
            }
            guard !stageThenImport.targetFacetIDs.isEmpty else {
                throw XcircuiteOperationRegistryError.missingTargetFacet(
                    stageThenImport.registration.key
                )
            }
            try Self.validateVerificationRequirements(
                stageThenImport.requiredVerification,
                operationKey: stageThenImport.registration.key
            )
            guard stageThenImportsByKey.updateValue(
                stageThenImport,
                forKey: stageThenImport.registration.key
            ) == nil else {
                throw XcircuiteOperationRegistryError.duplicateStageThenImportHandler(
                    stageThenImport.registration.key
                )
            }
        }
        try Self.validateVerificationStageContracts(
            orderedMutations.flatMap(\.requiredVerification)
                + orderedStageThenImports.flatMap(\.requiredVerification)
        )
        if let registration = registrations.first {
            throw XcircuiteOperationRegistryError.unsupportedGenericRegistrationKind(
                registration.kind
            )
        }
        let ordered = (
            registrations
                + orderedStages.map(\.registration)
                + orderedMutations.map(\.registration)
                + orderedStageThenImports.map(\.registration)
        )
            .sorted { $0.key < $1.key }
        var byKey: [XcircuiteOperationKey: XcircuiteOperationRegistration] = [:]
        for registration in ordered {
            guard !registration.handlerVersion.isEmpty else {
                throw XcircuiteOperationRegistryError.invalidHandlerVersion(
                    registration.handlerVersion
                )
            }
            guard !registration.handlerIdentity.isEmpty else {
                throw XcircuiteOperationRegistryError.invalidHandlerIdentity(
                    registration.handlerIdentity
                )
            }
            if registration.kind == .stage,
               stagesByKey[registration.key] == nil {
                throw XcircuiteOperationRegistryError.stageRegistrationWithoutFactory(
                    registration.key
                )
            }
            if registration.kind == .mutation,
               mutationsByKey[registration.key] == nil {
                throw XcircuiteOperationRegistryError.mutationRegistrationWithoutHandler(
                    registration.key
                )
            }
            if registration.kind == .stageThenImport,
               stageThenImportsByKey[registration.key] == nil {
                throw XcircuiteOperationRegistryError.mutationRegistrationWithoutHandler(
                    registration.key
                )
            }
            guard byKey.updateValue(registration, forKey: registration.key) == nil else {
                throw XcircuiteOperationRegistryError.duplicateRegistration(registration.key)
            }
        }
        let orderedBehavioralEvidence = behavioralEvidence.sorted {
            $0.operationKey < $1.operationKey
        }
        var behaviorByKey: [
            XcircuiteOperationKey: XcircuiteVerifiedOperationBehavioralEvidence
        ] = [:]
        for evidence in orderedBehavioralEvidence {
            guard let registration = byKey[evidence.operationKey] else {
                throw XcircuiteOperationRegistryError
                    .behavioralEvidenceWithoutRegistration(evidence.operationKey)
            }
            guard evidence.handlerVersion == registration.handlerVersion,
                  evidence.handlerIdentity == registration.handlerIdentity else {
                throw XcircuiteOperationRegistryError
                    .behavioralEvidenceRegistrationMismatch(evidence.operationKey)
            }
            guard behaviorByKey.updateValue(
                evidence,
                forKey: evidence.operationKey
            ) == nil else {
                throw XcircuiteOperationRegistryError
                    .duplicateBehavioralEvidence(evidence.operationKey)
            }
        }
        let orderedQualifications = productionQualifications.sorted {
            $0.operationKey < $1.operationKey
        }
        var qualificationsByKey: [
            XcircuiteOperationKey: XcircuiteVerifiedOperationProductionQualification
        ] = [:]
        for qualification in orderedQualifications {
            guard let registration = byKey[qualification.operationKey] else {
                throw XcircuiteOperationRegistryError
                    .qualificationWithoutRegistration(qualification.operationKey)
            }
            guard let behavior = behaviorByKey[qualification.operationKey] else {
                throw XcircuiteOperationRegistryError
                    .qualificationWithoutBehavioralEvidence(qualification.operationKey)
            }
            guard qualification.handlerVersion == registration.handlerVersion,
                  qualification.handlerIdentity == registration.handlerIdentity,
                  qualification.handlerVersion == behavior.handlerVersion,
                  qualification.handlerIdentity == behavior.handlerIdentity else {
                throw XcircuiteOperationRegistryError
                    .qualificationRegistrationMismatch(qualification.operationKey)
            }
            guard qualificationsByKey.updateValue(
                qualification,
                forKey: qualification.operationKey
            ) == nil else {
                throw XcircuiteOperationRegistryError
                    .duplicateProductionQualification(qualification.operationKey)
            }
        }
        let orderedBlockers = blockers.sorted { $0.operationKey < $1.operationKey }
        var blockersByKey: [XcircuiteOperationKey: XcircuiteOperationBlocker] = [:]
        for blocker in orderedBlockers {
            guard byKey[blocker.operationKey] != nil else {
                throw XcircuiteOperationRegistryError
                    .blockedOperationNotRegistered(blocker.operationKey)
            }
            guard !blocker.reasonCode.isEmpty else {
                throw XcircuiteOperationRegistryError
                    .invalidBlockerReason(blocker.operationKey)
            }
            guard blockersByKey.updateValue(
                blocker,
                forKey: blocker.operationKey
            ) == nil else {
                throw XcircuiteOperationRegistryError
                    .duplicateBlocker(blocker.operationKey)
            }
        }
        self.registrations = ordered
        self.stageRegistrations = orderedStages
        self.mutationRegistrations = orderedMutations
        self.stageThenImportRegistrations = orderedStageThenImports
        self.behavioralEvidence = orderedBehavioralEvidence
        self.productionQualifications = orderedQualifications
        self.blockers = orderedBlockers
        self.registrationsByKey = byKey
        self.stageRegistrationsByKey = stagesByKey
        self.mutationRegistrationsByKey = mutationsByKey
        self.stageThenImportRegistrationsByKey = stageThenImportsByKey
        self.behavioralEvidenceByKey = behaviorByKey
        self.productionQualificationsByKey = qualificationsByKey
        self.blockersByKey = blockersByKey
    }

    public static let empty = Self()

    public func registration(
        for key: XcircuiteOperationKey
    ) -> XcircuiteOperationRegistration? {
        registrationsByKey[key]
    }

    public func readiness(
        for key: XcircuiteOperationKey
    ) -> XcircuiteOperationReadinessState {
        guard registrationsByKey[key] != nil else { return .declared }
        if blockersByKey[key] != nil { return .blocked }
        if productionQualificationsByKey[key] != nil { return .productionQualified }
        if behavioralEvidenceByKey[key] != nil { return .behaviorallyVerified }
        return .registered
    }

    public func isCandidateMutationExecutable(
        _ key: XcircuiteOperationKey
    ) -> Bool {
        guard let registration = registrationsByKey[key],
              blockersByKey[key] == nil else {
            return false
        }
        switch registration.kind {
        case .mutation:
            return mutationRegistrationsByKey[key] != nil
        case .stageThenImport:
            return stageThenImportRegistrationsByKey[key] != nil
        case .stage, .policy:
            return false
        }
    }

    public func projectedMaturity(
        for key: XcircuiteOperationKey
    ) -> XcircuiteOperationMaturity {
        switch readiness(for: key) {
        case .declared:
            .planned
        case .registered:
            .availableUnqualified
        case .behaviorallyVerified, .productionQualified:
            .implemented
        case .blocked:
            .partial
        }
    }

    public func stageRegistration(
        for key: XcircuiteOperationKey
    ) -> XcircuiteFlowStageRegistration? {
        stageRegistrationsByKey[key]
    }

    public func mutationRegistration(
        for key: XcircuiteOperationKey
    ) -> XcircuiteMutationRegistration? {
        mutationRegistrationsByKey[key]
    }

    public func stageThenImportRegistration(
        for key: XcircuiteOperationKey
    ) -> XcircuiteStageThenImportRegistration? {
        stageThenImportRegistrationsByKey[key]
    }

    public func verifiedBehavioralEvidence(
        for key: XcircuiteOperationKey
    ) -> XcircuiteVerifiedOperationBehavioralEvidence? {
        behavioralEvidenceByKey[key]
    }

    public func productionQualification(
        for key: XcircuiteOperationKey
    ) -> XcircuiteVerifiedOperationProductionQualification? {
        productionQualificationsByKey[key]
    }

    public func blocker(
        for key: XcircuiteOperationKey
    ) -> XcircuiteOperationBlocker? {
        blockersByKey[key]
    }

    private static func validateVerificationRequirements(
        _ requirements: [XcircuiteVerificationRequirement],
        operationKey: XcircuiteOperationKey
    ) throws {
        var requirementIDs = Set<String>()
        for requirement in requirements {
            let isCommonContractValid = !requirement.requirementID.isEmpty
                && !requirement.requiredEvidenceType.isEmpty
                && requirementIDs.insert(requirement.requirementID).inserted
            let isKindContractValid: Bool
            switch requirement.kind {
            case .flowStage:
                isKindContractValid = requirement.stageID?.isEmpty == false
                    && Self.isValidIdentifier(requirement.stageID, kind: .stageID)
                    && requirement.canonicalResultLogicalID?.isEmpty == false
                    && Self.isValidIdentifier(
                        requirement.canonicalResultLogicalID,
                        kind: .artifactID
                    )
                    && requirement.attestationLogicalID?.isEmpty == false
                    && Self.isValidIdentifier(
                        requirement.attestationLogicalID,
                        kind: .artifactID
                    )
                    && requirement.canonicalResultLogicalID
                        != requirement.attestationLogicalID
            case .review, .approval, .qualification, .retention:
                isKindContractValid = requirement.stageID == nil
                    && requirement.canonicalResultLogicalID == nil
                    && requirement.attestationLogicalID == nil
            }
            guard isCommonContractValid, isKindContractValid else {
                throw XcircuiteOperationRegistryError.invalidVerificationRequirement(
                    operationKey: operationKey,
                    requirementID: requirement.requirementID
                )
            }
        }
    }

    private static func validateVerificationStageContracts(
        _ requirements: [XcircuiteVerificationRequirement]
    ) throws {
        var requirementsByStageID: [String: XcircuiteVerificationRequirement] = [:]
        for requirement in requirements where requirement.kind == .flowStage {
            guard let stageID = requirement.stageID else {
                continue
            }
            if let existing = requirementsByStageID[stageID] {
                guard existing.requiredEvidenceType == requirement.requiredEvidenceType,
                      existing.canonicalResultLogicalID
                        == requirement.canonicalResultLogicalID,
                      existing.attestationLogicalID
                        == requirement.attestationLogicalID else {
                    throw XcircuiteOperationRegistryError
                        .conflictingVerificationStageContract(stageID: stageID)
                }
            } else {
                requirementsByStageID[stageID] = requirement
            }
        }
    }

    private static func isValidIdentifier(
        _ value: String?,
        kind: FlowIdentifierKind
    ) -> Bool {
        guard let value else {
            return false
        }
        do {
            try FlowIdentifierValidator().validate(value, kind: kind)
            return true
        } catch {
            return false
        }
    }
}
