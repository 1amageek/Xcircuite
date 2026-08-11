import CoreSpice
import DRCEngine
import Foundation
import LayoutCommands
import LVSEngine
import PEXEngine
import DesignFlowKernel

public struct XcircuiteActionDomainSnapshotBuilder: Sendable {
    private let operationRegistry: XcircuiteOperationRegistry

    public init(operationRegistry: XcircuiteOperationRegistry = .empty) {
        self.operationRegistry = operationRegistry
    }

    public func snapshot(
        runID: String,
        generatedAt: String
    ) throws -> XcircuitePlanningActionDomainSnapshot {
        try FlowIdentifierValidator().validate(runID, kind: .runID)
        let simulationDomain = try XcircuiteSimulationActionDomainSupplement().applying(
            to: canonicalDomain(CoreSpiceActionDomainExporter().snapshot())
        )
        let pexDomain = try XcircuitePEXActionDomainSupplement().applying(
            to: canonicalDomain(PEXActionDomainExporter().snapshot())
        )
        var declarations = try [
            canonicalDomain(LayoutActionDomainExporter().snapshot()),
            canonicalDomain(DRCActionDomainExporter().snapshot()),
            canonicalDomain(LVSActionDomainExporter().snapshot()),
            pexDomain,
            simulationDomain,
            logicDesignDomain(),
            logicExecutionDomain(),
            rtlVerificationDomain(),
            dftDomain(),
            physicalDesignDomain(),
            timingDomain(),
            pdkDomain(),
            toolQualificationDomain(),
            electricalSignoffDomain(),
            releaseDomain(),
        ]
        declarations.append(contentsOf: candidateMutationDomains())
        let domains = declarations
            .map(projectRegistryState)
            .sorted { $0.domainID < $1.domainID }

        return XcircuitePlanningActionDomainSnapshot(
            runID: runID,
            generatedAt: generatedAt,
            domains: domains
        )
    }

    private func canonicalDomain<T: Encodable>(_ domain: T) throws -> XcircuiteActionDomain {
        let encoder = JSONEncoder()
        let data = try encoder.encode(domain)
        return try JSONDecoder().decode(XcircuiteActionDomain.self, from: data)
    }

    private func projectRegistryState(
        _ domain: XcircuiteActionDomain
    ) -> XcircuiteActionDomain {
        let operations = domain.operations.map { declaration in
            var operation = declaration
            let key = XcircuiteOperationKey(
                domainID: domain.domainID,
                operationID: declaration.operationID
            )
            let readiness = operationRegistry.readiness(for: key)
            let registration = operationRegistry.registration(for: key)
            operation.readinessState = readiness
            operation.registrationKind = registration?.kind
            operation.handlerVersion = registration?.handlerVersion
            operation.handlerIdentity = registration?.handlerIdentity
            operation.candidateMutationExecutable = operationRegistry
                .isCandidateMutationExecutable(key)
            operation.maturity = operationRegistry.projectedMaturity(for: key)
            return operation
        }
        return XcircuiteActionDomain(
            domainID: domain.domainID,
            ownerPackages: domain.ownerPackages,
            operations: operations
        )
    }

    private func logicDesignDomain() -> XcircuiteActionDomain {
        domain(
            id: "logic-design",
            owner: "LogicDesign",
            operations: [
                operation("logic.elaborate", artifacts: ["logic-design", "logic-elaboration-result"]),
                operation("logic.power-intent", artifacts: ["logic-design", "power-intent-result"]),
            ]
        )
    }

    private func logicExecutionDomain() -> XcircuiteActionDomain {
        domain(
            id: "logic-execution",
            owner: "LogicEngine",
            operations: [
                operation("logic.lower", artifacts: ["logic-execution-design", "logic-lowering-result"]),
                operation("logic.synthesize", artifacts: ["mapped-design", "logic-synthesis-result"]),
                operation("logic.simulate", artifacts: ["logic-waveform", "logic-simulation-report"]),
                operation("logic.equivalence", artifacts: ["logic-equivalence-evidence"]),
                operation("logic.evidence-validation", artifacts: ["logic-evidence-validation"]),
            ]
        )
    }

    private func rtlVerificationDomain() -> XcircuiteActionDomain {
        domain(
            id: "rtl-verification",
            owner: "RTLVerificationEngine",
            operations: [
                operation("rtl.lint", artifacts: ["rtl-lint-report"]),
                operation("rtl.cdc", artifacts: ["rtl-cdc-report"]),
                operation("rtl.rdc", artifacts: ["rtl-rdc-report"]),
                operation("rtl.equivalence", artifacts: ["rtl-equivalence-report"]),
            ]
        )
    }

    private func dftDomain() -> XcircuiteActionDomain {
        domain(
            id: "dft",
            owner: "DFTEngine",
            operations: [
                operation("dft.scan", artifacts: ["test-design", "scan-report"]),
                operation("dft.atpg", artifacts: ["test-patterns", "fault-coverage-report"]),
                operation("dft.bist", artifacts: ["bist-report"]),
                operation("dft.oracle-correlation", artifacts: ["dft-oracle-correlation"]),
            ]
        )
    }

    private func physicalDesignDomain() -> XcircuiteActionDomain {
        domain(
            id: "physical-design",
            owner: "PhysicalDesignEngine",
            operations: [
                operation("physical.floorplan", artifacts: ["physical-design", "physical-report"]),
                operation("physical.place", artifacts: ["physical-design", "placement-report"]),
                operation("physical.power", artifacts: ["physical-design", "power-plan-report"]),
                operation("physical.cts", artifacts: ["physical-design", "cts-report"]),
                operation("physical.global-route", artifacts: ["physical-design", "global-route-report"]),
                operation("physical.detailed-route", artifacts: ["physical-design", "detailed-route-report"]),
                operation("physical.eco", artifacts: ["physical-design-diff", "physical-report"]),
                operation("physical.antenna", artifacts: ["antenna-report"]),
                operation("physical.dfm", artifacts: ["density-fill-report"]),
                operation("physical.review", artifacts: ["physical-review-report"]),
            ]
        )
    }

    private func timingDomain() -> XcircuiteActionDomain {
        domain(
            id: "timing-signoff",
            owner: "TimingEngine",
            operations: [
                operation("timing.sta", artifacts: ["timing-sta-result"]),
                operation("timing.signal-integrity", artifacts: ["timing-signal-integrity-result"]),
            ]
        )
    }

    private func pdkDomain() -> XcircuiteActionDomain {
        domain(
            id: "pdk",
            owner: "PDKKit",
            operations: [
                operation("pdk.discover", artifacts: ["pdk-discovery-result"]),
                operation("pdk.validate", artifacts: ["pdk-validation-result"]),
                operation("pdk.validate-corpus", artifacts: ["pdk-corpus-validation-result"]),
                operation("pdk.inspect-standard-view", artifacts: ["pdk-standard-view-inspection"]),
                operation("pdk.inspect-rule-deck", artifacts: ["pdk-rule-deck-inspection"]),
                operation("pdk.compare-oracle", artifacts: ["pdk-oracle-comparison"]),
            ]
        )
    }

    private func toolQualificationDomain() -> XcircuiteActionDomain {
        domain(
            id: "tool-qualification",
            owner: "ToolQualification",
            operations: [
                operation(
                    "tool-qualification.process-evidence-build",
                    artifacts: ["tool-process-qualification-evidence"]
                ),
            ]
        )
    }

    private func electricalSignoffDomain() -> XcircuiteActionDomain {
        domain(
            id: "electrical-signoff",
            owner: "ElectricalSignoffEngine",
            operations: [
                operation("electrical-signoff.standard-layout-import", artifacts: ["electrical-standard-physical-snapshot"]),
                operation("electrical-signoff", artifacts: ["electrical-signoff-report"]),
                operation("electrical-signoff.corpus", artifacts: ["electrical-corpus-report"]),
                operation("electrical-signoff.repair-revision", artifacts: ["electrical-repair-revision"]),
            ]
        )
    }

    private func releaseDomain() -> XcircuiteActionDomain {
        domain(
            id: "release",
            owner: "ReleaseEngine",
            operations: [
                operation("release.evidence-assembly", artifacts: ["release-evidence-bundle"]),
                operation("release.authorization", artifacts: ["release-authorization-decision"]),
                operation("release.signoff", artifacts: ["signoff-bundle"]),
                operation("release.tapeout", artifacts: ["tapeout-release"]),
            ]
        )
    }

    private func candidateMutationDomains() -> [XcircuiteActionDomain] {
        var operationsByDomain: [
            String: [XcircuiteActionDomainOperation]
        ] = [:]
        for registration in operationRegistry.mutationRegistrations {
            operationsByDomain[
                registration.registration.key.domainID,
                default: []
            ].append(candidateMutationOperation(
                operationID: registration.registration.key.operationID,
                inputSchemaID: registration.inputSchemaID,
                requirements: registration.requiredVerification,
                importsStageResult: false
            ))
        }
        for registration in operationRegistry.stageThenImportRegistrations {
            operationsByDomain[
                registration.registration.key.domainID,
                default: []
            ].append(candidateMutationOperation(
                operationID: registration.registration.key.operationID,
                inputSchemaID: registration.inputSchemaID,
                requirements: registration.requiredVerification,
                importsStageResult: true
            ))
        }
        return operationsByDomain.map { domainID, operations in
            XcircuiteActionDomain(
                domainID: domainID,
                ownerPackages: ["DesignDatabase", "Xcircuite"],
                operations: operations.sorted {
                    $0.operationID < $1.operationID
                }
            )
        }.sorted { $0.domainID < $1.domainID }
    }

    private func candidateMutationOperation(
        operationID: String,
        inputSchemaID: String,
        requirements: [XcircuiteVerificationRequirement],
        importsStageResult: Bool
    ) -> XcircuiteActionDomainOperation {
        XcircuiteActionDomainOperation(
            operationID: operationID,
            maturity: .planned,
            inputRefs: [inputSchemaID],
            preconditions: [
                "exact-edit-scope",
                "typed-mutation-input",
                "content-identity-verified",
            ],
            effects: importsStageResult
                ? [
                    "stage-result-imported",
                    "candidate-revision-created",
                    "protected-reference-unchanged",
                ]
                : [
                    "candidate-revision-created",
                    "protected-reference-unchanged",
                ],
            producedArtifacts: importsStageResult
                ? [
                    "flow-stage-result",
                    "design-mutation-plan",
                    "design-commit-receipt",
                    "candidate-revision",
                ]
                : [
                    "design-mutation-plan",
                    "design-commit-receipt",
                    "candidate-revision",
                ],
            verificationGates: requirements.map(\.requirementID).sorted(),
            reversible: true
        )
    }

    private func domain(
        id: String,
        owner: String,
        operations: [XcircuiteActionDomainOperation]
    ) -> XcircuiteActionDomain {
        XcircuiteActionDomain(domainID: id, ownerPackages: [owner], operations: operations)
    }

    private func operation(
        _ id: String,
        artifacts: [String]
    ) -> XcircuiteActionDomainOperation {
        XcircuiteActionDomainOperation(
            operationID: id,
            maturity: .planned,
            inputRefs: ["artifact-reference", "execution-provenance"],
            preconditions: ["input-artifact-integrity", "tool-qualification"],
            effects: ["persist-stage-result"],
            producedArtifacts: artifacts,
            verificationGates: ["artifact-integrity", "execution-provenance", id],
            reversible: false
        )
    }
}
