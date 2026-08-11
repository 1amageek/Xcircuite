import CircuiteFoundation
import DesignDatabaseCore
import DesignDatabaseRuntime

public enum XcircuiteCanonicalMutationRegistrations {
    public static let domainID = "design-database-mutation"
    public static let canonicalPageByteCount: UInt64 = 65_536
    public static let maximumValidationReadCount: UInt64 = 16_384

    public static func make(
        contributions: [DesignDatabaseRuntimeContribution],
        inputReader: any XcircuiteMutationInputReading
    ) throws -> [XcircuiteMutationRegistration] {
        try make(
            contributions: contributions,
            inputReader: inputReader,
            compilerFactories: XcircuiteDomainMutationPlanCompilerFactories
                .make()
        )
    }

    public static func make(
        contributions: [DesignDatabaseRuntimeContribution],
        inputReader: any XcircuiteMutationInputReading,
        compilerFactories: [XcircuiteMutationPlanCompilerFactory]
    ) throws -> [XcircuiteMutationRegistration] {
        let compilerFactoryRegistry: XcircuiteMutationPlanCompilerFactoryRegistry
        do {
            compilerFactoryRegistry = try XcircuiteMutationPlanCompilerFactoryRegistry(
                factories: compilerFactories
            )
        } catch let error {
            throw XcircuiteCanonicalMutationRegistrationError
                .compilerFactoryRegistryFailed(error)
        }
        var registrations: [XcircuiteMutationRegistration] = []
        for contribution in contributions.sorted(by: { $0.id < $1.id }) {
            guard let schemaMember = contribution.designSchemaMember else {
                throw XcircuiteCanonicalMutationRegistrationError
                    .missingDesignSchemaMember(
                        contributionID: contribution.id.rawValue
                    )
            }
            guard let adapter = contribution.mutationAdapter else {
                throw XcircuiteCanonicalMutationRegistrationError
                    .missingMutationAdapter(
                        contributionID: contribution.id.rawValue
                    )
            }
            for facet in adapter.supportedFacets.sorted(by: {
                $0.rawValue < $1.rawValue
            }) {
                registrations.append(
                    try registration(
                        contributionID: contribution.id.rawValue,
                        schemaMember: schemaMember,
                        adapter: adapter,
                        facet: facet,
                        inputReader: inputReader,
                        compilerFactoryRegistry: compilerFactoryRegistry
                    )
                )
            }
        }
        return registrations.sorted {
            $0.registration.key < $1.registration.key
        }
    }

    public static func inputSchemaID(
        schemaID: DesignSchemaID,
        schemaVersion: SchemaVersion,
        facet: DesignFacetID
    ) -> String {
        "canonical.\(schemaID.rawValue).v\(schemaVersion.major).\(facet.rawValue)"
    }

    public static func operationKey(
        for facet: DesignFacetID
    ) -> XcircuiteOperationKey {
        XcircuiteOperationKey(
            domainID: domainID,
            operationID: "canonical.replace.\(facet.rawValue)"
        )
    }

    private static func registration(
        contributionID: String,
        schemaMember: DesignSchemaBundleMember,
        adapter: any DesignDatabaseRuntimeMutationAdapter,
        facet: DesignFacetID,
        inputReader: any XcircuiteMutationInputReading,
        compilerFactoryRegistry: XcircuiteMutationPlanCompilerFactoryRegistry
    ) throws -> XcircuiteMutationRegistration {
        let key = operationKey(for: facet)
        let inputSchemaID = inputSchemaID(
            schemaID: schemaMember.schemaID,
            schemaVersion: schemaMember.version,
            facet: facet
        )
        let contracts = try XcircuiteCanonicalMutationVerificationContract.contracts(
            forFacetID: facet.rawValue
        )
        let flowVerificationRequirements = contracts.map { contract in
            XcircuiteVerificationRequirement(
                requirementID: "\(facet.rawValue)-\(contract.stageID)-flow-verification",
                kind: .flowStage,
                stageID: contract.stageID,
                requiredEvidenceType: contract.evidenceType,
                canonicalResultLogicalID: contract.canonicalResultLogicalID,
                attestationLogicalID: contract.attestationLogicalID
            )
        }
        let verificationRequirements = flowVerificationRequirements + [
            XcircuiteVerificationRequirement(
                requirementID: "\(facet.rawValue)-human-review",
                kind: .review,
                requiredEvidenceType: "human-review"
            ),
            XcircuiteVerificationRequirement(
                requirementID: "\(facet.rawValue)-human-approval",
                kind: .approval,
                requiredEvidenceType: "human-approval"
            ),
        ]
        let segmentID: DesignMutationPlanSegmentID
        do {
            segmentID = try DesignMutationPlanSegmentID(
                rawValue: "canonical-replace-\(facet.rawValue)"
            )
        } catch {
            throw XcircuiteCanonicalMutationRegistrationError.invalidSegmentID(
                facetID: facet.rawValue,
                reason: String(describing: error)
            )
        }
        let compilerContext = XcircuiteMutationPlanCompilerFactoryContext(
            inputSchemaID: inputSchemaID,
            schemaID: schemaMember.schemaID,
            schemaVersion: schemaMember.version,
            adapterVersion: adapter.adapterVersion,
            targetFacet: facet,
            segmentID: segmentID,
            inputReader: inputReader
        )
        let compiler: any XcircuiteMutationPlanCompiling
        if let factory = compilerFactoryRegistry.factory(
            schemaID: schemaMember.schemaID,
            facetID: facet
        ) {
            do {
                compiler = try factory.makeCompiler(compilerContext)
            } catch {
                throw XcircuiteCanonicalMutationRegistrationError
                    .domainCompilerConfigurationFailed(
                        facetID: facet.rawValue,
                        reason: String(describing: error)
                    )
            }
        } else {
            do {
                compiler = try XcircuiteCanonicalFacetImportMutationCompiler(
                    inputSchemaID: inputSchemaID,
                    schemaID: schemaMember.schemaID,
                    schemaVersion: schemaMember.version,
                    adapterVersion: adapter.adapterVersion,
                    targetFacet: facet,
                    segmentID: segmentID,
                    pageByteCount: canonicalPageByteCount,
                    validationReadCount: maximumValidationReadCount,
                    inputReader: inputReader
                )
            } catch let error {
                throw XcircuiteCanonicalMutationRegistrationError
                    .compilerConfigurationFailed(
                        facetID: facet.rawValue,
                        error: error
                    )
            }
        }
        return XcircuiteMutationRegistration(
            domainID: key.domainID,
            operationID: key.operationID,
            handlerVersion: adapter.adapterVersion,
            handlerIdentity: "\(contributionID).\(facet.rawValue)",
            inputSchemaID: inputSchemaID,
            targetFacetIDs: [facet],
            requiredVerification: verificationRequirements,
            compiler: compiler,
            proposer: XcircuiteCanonicalMutationActionProposer(
                operationKey: key,
                inputSchemaID: inputSchemaID,
                verificationGateIDs: verificationRequirements.map(\.requirementID)
            )
        )
    }
}
