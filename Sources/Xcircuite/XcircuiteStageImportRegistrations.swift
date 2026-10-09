import CircuiteFoundation
import DFTCore
import DFTDesignDatabaseSchema
import DesignDatabaseCore
import LayoutDesignDatabaseSchema
import LayoutIO
import PhysicalDesignDatabaseSchema

public enum XcircuiteStageImportRegistrations {
    public static let domainID = "design-database-stage-import"

    public static func make(
        executors: [XcircuiteFlowStageExecutorSpec],
        inputReader: any XcircuiteMutationInputReading
    ) throws -> [XcircuiteStageThenImportRegistration] {
        try executors.compactMap { spec in
            switch spec {
            case .layoutCommand(let layout):
                guard layout.standardLayoutExports.contains(where: {
                    $0.format == .gds || $0.format == .oasis
                }) else {
                    return nil
                }
                return try layoutRegistration(
                    spec: spec,
                    inputReader: inputReader
                )
            case .dftExecution(let dft):
                guard dft.operation == .scanInsertion else {
                    return nil
                }
                return try dftRegistration(
                    spec: spec,
                    inputReader: inputReader
                )
            case .physicalDesign:
                return try physicalRegistration(spec: spec, inputReader: inputReader)
            default:
                return nil
            }
        }.sorted { $0.registration.key < $1.registration.key }
    }

    private static func layoutRegistration(
        spec: XcircuiteFlowStageExecutorSpec,
        inputReader: any XcircuiteMutationInputReading
    ) throws -> XcircuiteStageThenImportRegistration {
        let facetID = try LayoutDatabaseFacet.layout.designFacetID
        let requirements = try verificationRequirements(for: facetID)
        let key = XcircuiteOperationKey(
            domainID: domainID,
            operationID: spec.stageID
        )
        return XcircuiteStageThenImportRegistration(
            domainID: key.domainID,
            handlerVersion: "flow-runtime-schema-8+layout-db-adapter-\(LayoutDesignDatabaseSchema.adapterVersion)",
            handlerIdentity: "Xcircuite.LayoutCommandFlowStageExecutor+LayoutDatabaseImportPlanner",
            spec: spec,
            inputSchemaID: XcircuiteLayoutDesignImportPlanner.inputSchemaID,
            targetFacetIDs: [facetID],
            requiredVerification: requirements,
            importPlanner: XcircuiteLayoutDesignImportPlanner(
                inputReader: inputReader
            ),
            proposer: XcircuiteCanonicalMutationActionProposer(
                operationKey: key,
                inputSchemaID: XcircuiteLayoutDesignImportPlanner.inputSchemaID,
                verificationGateIDs: requirements.map(\.requirementID)
            )
        )
    }

    private static func dftRegistration(
        spec: XcircuiteFlowStageExecutorSpec,
        inputReader: any XcircuiteMutationInputReading
    ) throws -> XcircuiteStageThenImportRegistration {
        let facetID = try DFTDatabaseFacet.design.designFacetID
        let requirements = try verificationRequirements(for: facetID)
        let key = XcircuiteOperationKey(
            domainID: domainID,
            operationID: spec.stageID
        )
        return XcircuiteStageThenImportRegistration(
            domainID: key.domainID,
            handlerVersion: "flow-runtime-schema-8+dft-db-adapter-\(DFTDesignDatabaseSchema.adapterVersion)",
            handlerIdentity: "Xcircuite.DFTFlowStageExecutor+DFTDatabaseImportPlanner",
            spec: spec,
            inputSchemaID: XcircuiteDFTDesignImportPlanner.inputSchemaID,
            targetFacetIDs: [facetID],
            requiredVerification: requirements,
            importPlanner: XcircuiteDFTDesignImportPlanner(
                inputReader: inputReader
            ),
            proposer: XcircuiteCanonicalMutationActionProposer(
                operationKey: key,
                inputSchemaID: XcircuiteDFTDesignImportPlanner.inputSchemaID,
                verificationGateIDs: requirements.map(\.requirementID)
            )
        )
    }

    private static func physicalRegistration(
        spec: XcircuiteFlowStageExecutorSpec,
        inputReader: any XcircuiteMutationInputReading
    ) throws -> XcircuiteStageThenImportRegistration {
        let facetID = try PhysicalDatabaseFacet.implementation.designFacetID
        let requirements = try verificationRequirements(for: facetID)
        let key = XcircuiteOperationKey(domainID: domainID, operationID: spec.stageID)
        return XcircuiteStageThenImportRegistration(
            domainID: key.domainID,
            handlerVersion: "flow-runtime-schema-8+physical-db-adapter-\(PhysicalDesignDatabaseSchema.adapterVersion)",
            handlerIdentity: "Xcircuite.PhysicalDesignFlowStageExecutor+PhysicalDatabaseMutationPlanCompiler",
            spec: spec, inputSchemaID: XcircuitePhysicalDesignImportPlanner.inputSchemaID,
            targetFacetIDs: [facetID], requiredVerification: requirements,
            importPlanner: XcircuitePhysicalDesignImportPlanner(inputReader: inputReader),
            proposer: XcircuiteCanonicalMutationActionProposer(operationKey: key,
                inputSchemaID: XcircuitePhysicalDesignImportPlanner.inputSchemaID,
                verificationGateIDs: requirements.map(\.requirementID)))
    }

    private static func verificationRequirements(
        for facetID: DesignFacetID
    ) throws -> [XcircuiteVerificationRequirement] {
        let flowRequirements = try XcircuiteCanonicalMutationVerificationContract
            .contracts(forFacetID: facetID.rawValue)
            .map { contract in
                XcircuiteVerificationRequirement(
                    requirementID: "\(facetID.rawValue)-\(contract.stageID)-flow-verification",
                    kind: .flowStage,
                    stageID: contract.stageID,
                    requiredEvidenceType: contract.evidenceType,
                    canonicalResultLogicalID: contract.canonicalResultLogicalID,
                    attestationLogicalID: contract.attestationLogicalID
                )
            }
        return flowRequirements + [
            XcircuiteVerificationRequirement(
                requirementID: "\(facetID.rawValue)-human-review",
                kind: .review,
                requiredEvidenceType: "human-review"
            ),
            XcircuiteVerificationRequirement(
                requirementID: "\(facetID.rawValue)-human-approval",
                kind: .approval,
                requiredEvidenceType: "human-approval"
            ),
        ]
    }
}
