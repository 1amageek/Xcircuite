public extension XcircuiteOperationRegistry {
    func makeCandidateStageEvidenceExtractorRegistry() throws
        -> XcircuiteCandidateStageEvidenceExtractorRegistry {
        let requirements = mutationRegistrations.flatMap(\.requiredVerification)
            + stageThenImportRegistrations.flatMap(\.requiredVerification)
        var requirementsByStageID: [String: XcircuiteVerificationRequirement] = [:]
        for requirement in requirements where requirement.kind == .flowStage {
            guard let stageID = requirement.stageID,
                  let canonicalResultLogicalID = requirement.canonicalResultLogicalID,
                  let attestationLogicalID = requirement.attestationLogicalID else {
                continue
            }
            if let existing = requirementsByStageID[stageID] {
                guard existing.requiredEvidenceType == requirement.requiredEvidenceType,
                      existing.canonicalResultLogicalID == canonicalResultLogicalID,
                      existing.attestationLogicalID == attestationLogicalID else {
                    throw XcircuiteOperationRegistryError
                        .conflictingVerificationStageContract(stageID: stageID)
                }
            } else {
                requirementsByStageID[stageID] = requirement
            }
        }

        return try XcircuiteCandidateStageEvidenceExtractorRegistry(
            extractors: requirementsByStageID.keys.sorted().compactMap { stageID in
                guard let requirement = requirementsByStageID[stageID],
                      let canonicalResultLogicalID
                        = requirement.canonicalResultLogicalID,
                      let attestationLogicalID = requirement.attestationLogicalID else {
                    return nil
                }
                return XcircuiteCandidateAttestationStageEvidenceExtractor(
                    stageID: stageID,
                    evidenceType: requirement.requiredEvidenceType,
                    canonicalResultLogicalID: canonicalResultLogicalID,
                    attestationLogicalID: attestationLogicalID
                )
            }
        )
    }
}
