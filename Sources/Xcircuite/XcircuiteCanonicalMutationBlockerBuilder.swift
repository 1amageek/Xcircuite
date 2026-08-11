public struct XcircuiteCanonicalMutationBlockerBuilder: Sendable {
    public init() {}

    public func blockers(
        for registrations: [XcircuiteMutationRegistration],
        stageThenImportRegistrations: [XcircuiteStageThenImportRegistration] = [],
        registeredVerificationStageIDs: Set<String>,
        existingBlockers: [XcircuiteOperationBlocker]
    ) -> [XcircuiteOperationBlocker] {
        let existingKeys = Set(existingBlockers.map(\.operationKey))
        let requirements = registrations.map {
            ($0.registration, $0.requiredVerification)
        } + stageThenImportRegistrations.map {
            ($0.registration, $0.requiredVerification)
        }
        let missingStageBlockers: [XcircuiteOperationBlocker] = requirements
            .compactMap { registration, requiredVerification in
            guard !existingKeys.contains(registration.key) else {
                return nil
            }
            let requiredStageIDs = requiredVerification.compactMap {
                $0.kind == .flowStage ? $0.stageID : nil
            }
            let missingStageIDs = requiredStageIDs.filter {
                !registeredVerificationStageIDs.contains($0)
            }
            guard !missingStageIDs.isEmpty else { return nil }
            return XcircuiteOperationBlocker(
                operationKey: registration.key,
                reasonCode: "verification-stage-unregistered:\(missingStageIDs.sorted().joined(separator: ","))"
            )
        }
        return (existingBlockers + missingStageBlockers).sorted {
            $0.operationKey < $1.operationKey
        }
    }
}
