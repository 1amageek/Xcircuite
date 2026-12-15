import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import DFTCore
import LayoutIO
import LogicIR
import LogicDesignSerialization
import Testing
@testable import Xcircuite

@Suite("Executable operation registry")
struct XcircuiteOperationRegistryTests {
    @Test("flow executor registration does not imply candidate mutation capability")
    func stageRegistrationIsNotCandidateMutation() throws {
        let spec = XcircuiteFlowStageExecutorSpec.logicElaboration(
            .init(
                sourceInput: .path("rtl/top.sv"),
                topDesignName: "Top"
            )
        )
        let registry = try XcircuiteOperationRegistry(
            stageRegistrations: [.init(spec: spec)]
        )
        let key = XcircuiteOperationKey(
            domainID: "logic-design",
            operationID: "logic.elaborate"
        )

        #expect(registry.readiness(for: key) == .registered)
        #expect(registry.registration(for: key)?.kind == .stage)
        #expect(registry.stageRegistration(for: key) != nil)
        #expect(!registry.isCandidateMutationExecutable(key))

        let snapshot = try XcircuiteActionDomainSnapshotBuilder(
            operationRegistry: registry
        ).snapshot(runID: "registry-stage", generatedAt: "2026-08-09T00:00:00Z")
        let domain = try #require(snapshot.domains.first { $0.domainID == key.domainID })
        let operation = try #require(
            domain.operations.first { $0.operationID == key.operationID }
        )
        #expect(operation.readinessState == .registered)
        #expect(operation.maturity == .availableUnqualified)
        #expect(operation.registrationKind == .stage)
        #expect(!operation.candidateMutationExecutable)
    }

    static func layoutMutationRegistry() throws -> XcircuiteOperationRegistry {
        let registration = XcircuiteMutationRegistration(
            domainID: "layout-edit",
            operationID: "layout.add-rect",
            handlerVersion: "1",
            handlerIdentity: "tests.layout-add-rect",
            inputSchemaID: "layout.add-rect.v1",
            targetFacetIDs: [try DesignFacetID(rawValue: "layout")],
            requiredVerification: [
                XcircuiteVerificationRequirement(
                    requirementID: "layout-drc",
                    kind: .flowStage,
                    stageID: "drc.native",
                    requiredEvidenceType: "drc-result",
                    canonicalResultLogicalID: "drc-stage-result",
                    attestationLogicalID: "drc-candidate-attestation"
                ),
            ],
            compiler: EmptyMutationCompiler(),
            proposer: EmptyActionProposer()
        )
        return try XcircuiteOperationRegistry(
            mutationRegistrations: [registration]
        )
    }

    @Test("candidate capability requires a concrete mutation compiler")
    func mutationRegistrationProjectsExecutableCapability() throws {
        let key = XcircuiteOperationKey(
            domainID: "layout-edit",
            operationID: "layout.add-rect"
        )
        let registry = try Self.layoutMutationRegistry()

        #expect(registry.isCandidateMutationExecutable(key))
        #expect(registry.mutationRegistration(for: key)?.inputSchemaID == "layout.add-rect.v1")
        let extractor = try #require(
            registry.makeCandidateStageEvidenceExtractorRegistry()
                .extractor(for: "drc.native")
        )
        #expect(extractor.evidenceType == "drc-result")
        #expect(extractor.canonicalResultLogicalID == "drc-stage-result")
        #expect(extractor.attestationLogicalID == "drc-candidate-attestation")

        let snapshot = try XcircuiteActionDomainSnapshotBuilder(
            operationRegistry: registry
        ).snapshot(runID: "registry-mutation", generatedAt: "2026-08-09T00:00:00Z")
        let domain = try #require(snapshot.domains.first { $0.domainID == key.domainID })
        let operation = try #require(
            domain.operations.first { $0.operationID == key.operationID }
        )
        #expect(operation.readinessState == .registered)
        #expect(operation.registrationKind == .mutation)
        #expect(operation.handlerVersion == "1")
        #expect(operation.candidateMutationExecutable)
    }

    @Test("all canonical database facets have concrete mutation registrations")
    func canonicalFacetRegistrationsAreComplete() throws {
        let registrations = try XcircuiteCanonicalMutationRegistrations.make(
            contributions: XcircuiteCanonicalDesignDatabaseContributions.make(),
            inputReader: EmptyMutationInputReader()
        )

        #expect(registrations.count == 13)
        #expect(Set(registrations.map(\.registration.key.domainID)) == [
            XcircuiteCanonicalMutationRegistrations.domainID,
        ])
        #expect(Set(registrations.flatMap(\.targetFacetIDs).map(\.rawValue)) == [
            "circuit.structural",
            "dft.design",
            "layout.physical",
            "logic.actual-cell-artifacts",
            "logic.gate",
            "logic.power-intent",
            "logic.rtl",
            "parasitic.corner-bound",
            "pdk.process",
            "pdk.profile",
            "physical.implementation",
            "standard-cell.library",
            "timing.design",
        ])
        #expect(registrations.allSatisfy { $0.targetFacetIDs.count == 1 })
        let profile = try #require(registrations.first { $0.targetFacetIDs.first?.rawValue == "pdk.profile" })
        #expect(profile.compiler is ProfileCanonicalMutationCompiler)
        #expect(profile.requiredVerification.map(\.kind) == [.review, .approval])
        #expect(registrations.allSatisfy {
            $0.requiredVerification.contains { $0.kind == .review }
                && $0.requiredVerification.contains { $0.kind == .approval }
        })
        let verificationContracts: [String: Set<String>] = Dictionary(
            uniqueKeysWithValues: registrations.compactMap {
                registration -> (String, Set<String>)? in
                guard let facetID = registration.targetFacetIDs.first?.rawValue else {
                    return nil
                }
                let contracts = registration.requiredVerification.compactMap {
                    requirement -> String? in
                    guard requirement.kind == .flowStage,
                          let stageID = requirement.stageID,
                          let canonicalResultLogicalID
                            = requirement.canonicalResultLogicalID else {
                        return nil
                    }
                    return stageID + "|" + canonicalResultLogicalID
                }
                return (facetID, Set(contracts))
            }
        )
        #expect(verificationContracts == [
            "logic.actual-cell-artifacts": ["logic.equivalence|logic-equivalence-result"],
            "pdk.profile": [],
            "circuit.structural": [
                "simulation.core-spice|corespice-simulation-result",
                "signoff.lvs|lvs-execution-result",
            ],
            "dft.design": ["dft.oracle-correlation|dft-oracle-correlation"],
            "layout.physical": [
                "drc.native|drc-execution-result",
                "signoff.lvs|lvs-execution-result",
            ],
            "logic.gate": ["logic.equivalence|logic-equivalence-result"],
            "logic.power-intent": ["logic.power-intent|logic.power-intent-domain-result"],
            "logic.rtl": [
                "logic.synthesize|logic-synthesis-result",
                "rtl.lint|rtl-verification-result",
            ],
            "parasitic.corner-bound": ["pex.extract|pex-run-result"],
            "pdk.process": ["pdk.validate|pdk.validate-domain-result"],
            "physical.implementation": [
                "physical.review|physical-design-review-packet",
                "pex.extract|pex-run-result", "timing.sta|timing-sta-result",
                "drc.native|drc-execution-result", "signoff.lvs|lvs-execution-result",
            ],
            "standard-cell.library": ["pdk.inspect-standard-view|pdk.inspect-standard-view-domain-result"],
            "timing.design": ["timing.sta|timing-sta-result"],
        ])
        let logicRegistrations = registrations.filter {
            $0.targetFacetIDs.first?.rawValue.hasPrefix("logic.") == true
        }
        #expect(logicRegistrations.count == 4)
        #expect(logicRegistrations.allSatisfy {
            $0.compiler is XcircuiteLogicMutationPlanCompiler
        })
        let circuitRegistration = try #require(registrations.first {
            $0.targetFacetIDs.contains(
                try DesignFacetID(rawValue: "circuit.structural")
            )
        })
        #expect(
            circuitRegistration.compiler
                is XcircuiteCanonicalFacetImportMutationCompiler
        )
    }

    @Test("one verification stage cannot expose conflicting evidence contracts")
    func conflictingVerificationStageContractsAreRejected() throws {
        func registration(
            operationID: String,
            canonicalResultLogicalID: String
        ) throws -> XcircuiteMutationRegistration {
            XcircuiteMutationRegistration(
                domainID: "layout-edit",
                operationID: operationID,
                handlerVersion: "1",
                handlerIdentity: "tests." + operationID,
                inputSchemaID: operationID + ".v1",
                targetFacetIDs: [try DesignFacetID(rawValue: "layout")],
                requiredVerification: [
                    XcircuiteVerificationRequirement(
                        requirementID: operationID + "-drc",
                        kind: .flowStage,
                        stageID: "drc.native",
                        requiredEvidenceType: "drc-result",
                        canonicalResultLogicalID: canonicalResultLogicalID,
                        attestationLogicalID: "drc-candidate-attestation"
                    ),
                ],
                compiler: EmptyMutationCompiler(),
                proposer: EmptyActionProposer()
            )
        }

        do {
            _ = try XcircuiteOperationRegistry(
                mutationRegistrations: [
                    registration(
                        operationID: "layout.add-rect",
                        canonicalResultLogicalID: "drc-result-a"
                    ),
                    registration(
                        operationID: "layout.move-shape",
                        canonicalResultLogicalID: "drc-result-b"
                    ),
                ]
            )
            Issue.record("A stage cannot attest two conflicting canonical outputs.")
        } catch let error as XcircuiteOperationRegistryError {
            #expect(
                error == .conflictingVerificationStageContract(
                    stageID: "drc.native"
                )
            )
        }
    }

    @Test("Logic registry compiler emits object-aware identities from exact input")
    func logicRegistryCompilerIsBehavioral() async throws {
        let design = RTLDesign(
            topModuleName: "top",
            modules: [RTLModule(id: "module-top", name: "top")]
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let payload = try encoder.encode(design)
        let registrations = try XcircuiteCanonicalMutationRegistrations.make(
            contributions: XcircuiteCanonicalDesignDatabaseContributions.make(),
            inputReader: FixedMutationInputReader(payload: Array(payload))
        )
        let registration = try #require(registrations.first {
            $0.targetFacetIDs.first?.rawValue == "logic.rtl"
        })
        let databaseID = try DesignDatabaseID(high: 41, low: 1)
        let baseRevision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 41, low: 2)
        )
        let schemaDigest = try SHA256ContentDigester().digest(
            data: Data("logic-registry-schema".utf8)
        )
        let dependencyDigest = try SHA256ContentDigester().digest(
            data: Data("logic-registry-dependency".utf8)
        )
        let graphDigest = try SHA256ContentDigester().digest(
            data: Data("logic-registry-graph".utf8)
        )
        let snapshot = try RegistryCompilerSnapshot(
            revision: baseRevision,
            schemaDigest: schemaDigest,
            dependencyDigest: dependencyDigest,
            graphDigest: graphDigest
        )
        let binding = try fixtureArtifactBinding(
            artifactID: "logic-rtl-mutation-input",
            path: "registry/logic-rtl.json",
            kind: .report,
            format: .json,
            sha256: try fixtureSHA256(data: payload),
            byteCount: UInt64(payload.count)
        )
        let operationID = try DesignDatabaseOperationID(
            rawValue: "logic-registry-compile"
        )
        let editScope = try XcircuiteDesignEditScope(
            targetMountID: XcircuiteDatabaseMountID(rawValue: "logic-design"),
            databaseID: databaseID,
            baseRevision: baseRevision,
            dependencyRootDigest: dependencyDigest,
            semanticGraphDigest: graphDigest,
            resolutionEvidenceDigest: try SHA256ContentDigester().digest(
                data: Data("logic-registry-resolution".utf8)
            ),
            operationID: operationID,
            budget: XcircuiteDesignEditBudget(
                maximumPayloadByteCount: 1_048_576,
                maximumPrimitiveMutationCount: 64,
                maximumValidationWorkUnitCount: 64
            )
        )
        let request = XcircuiteMutationPlanCompilationRequest(
            editScope: editScope,
            sourceReferences: [
                XcircuitePlanningReference(
                    refID: "logic-rtl-source",
                    kind: registration.inputSchemaID,
                    artifactID: binding.reference.id.description
                ),
            ],
            mutationInputArtifact: binding,
            designSchemaBundleDigest: schemaDigest,
            parameterHints: [:]
        )

        let plan = try await registration.compiler.compileMutationPlan(
            request,
            baseSnapshot: DesignReadSnapshotView(snapshot)
        )
        let segment = try #require(plan.segments.first)
        #expect(plan.baseRevision == baseRevision)
        #expect(segment.targetFacet.rawValue == "logic.rtl")
        #expect(segment.adapterVersion == "4.0.0")
        #expect(segment.identityPlan.provisionalEntityIDs.count == 2)
        #expect(
            segment.identityPlan.provisionalRelationOccurrenceIDs.count == 1
        )
        #expect(segment.payload != Array(payload))
        #expect(await snapshot.close() == .closed)
    }

    @Test("canonical mutations remain blocked until exact verification stages exist")
    func canonicalMutationVerificationAdmissionIsExact() throws {
        let registrations = try XcircuiteCanonicalMutationRegistrations.make(
            contributions: XcircuiteCanonicalDesignDatabaseContributions.make(),
            inputReader: EmptyMutationInputReader()
        )
        let missingStageBlockers = XcircuiteCanonicalMutationBlockerBuilder().blockers(
            for: registrations,
            registeredVerificationStageIDs: [],
            existingBlockers: []
        )
        let blockedRegistry = try XcircuiteOperationRegistry(
            mutationRegistrations: registrations,
            blockers: missingStageBlockers
        )

        let staged = registrations.filter { $0.targetFacetIDs.first?.rawValue != "pdk.profile" }
        #expect(staged.count == 12)
        #expect(missingStageBlockers.count == staged.count)
        #expect(staged.allSatisfy {
            blockedRegistry.readiness(for: $0.registration.key) == .blocked
                && !blockedRegistry.isCandidateMutationExecutable($0.registration.key)
        })
        let profile = try #require(registrations.first { $0.targetFacetIDs.first?.rawValue == "pdk.profile" })
        #expect(blockedRegistry.readiness(for: profile.registration.key) == .registered)
        #expect(blockedRegistry.isCandidateMutationExecutable(profile.registration.key))
        #expect(profile.requiredVerification.map(\.kind) == [.review, .approval])

        let registeredStageIDs = Set(registrations.flatMap {
            $0.requiredVerification.compactMap {
                $0.kind == .flowStage ? $0.stageID : nil
            }
        })
        let admittedBlockers = XcircuiteCanonicalMutationBlockerBuilder().blockers(
            for: registrations,
            registeredVerificationStageIDs: registeredStageIDs,
            existingBlockers: []
        )
        let admittedRegistry = try XcircuiteOperationRegistry(
            mutationRegistrations: registrations,
            blockers: admittedBlockers
        )
        let snapshot = try XcircuiteActionDomainSnapshotBuilder(
            operationRegistry: admittedRegistry
        ).snapshot(
            runID: "canonical-mutation-registry",
            generatedAt: "2026-08-10T00:00:00Z"
        )
        let domain = try #require(snapshot.domains.first {
            $0.domainID == XcircuiteCanonicalMutationRegistrations.domainID
        })

        #expect(admittedBlockers.isEmpty)
        #expect(domain.operations.count == registrations.count)
        #expect(domain.operations.allSatisfy {
            $0.readinessState == .registered
                && $0.registrationKind == .mutation
                && $0.candidateMutationExecutable
        })
    }

    @Test("stage import capability is projected only for canonical transforms")
    func stageImportCapabilityIsExact() throws {
        let layoutSpec = XcircuiteFlowStageExecutorSpec.layoutCommand(
            .init(
                stageID: "layout.command",
                requestPath: "inputs/layout-command.json",
                standardLayoutExports: [
                    LayoutCommandStandardLayoutExportSpec(
                        artifactID: "layout-oasis",
                        format: .oasis,
                        technologyInput: .path("inputs/layout-tech.json")
                    ),
                ]
            )
        )
        let scanInsertionSpec = XcircuiteFlowStageExecutorSpec.dftExecution(
            .init(
                stageID: "dft.scan-insertion",
                operation: .scanInsertion,
                requestPath: "inputs/dft-scan-insertion.json"
            )
        )
        let atpgSpec = XcircuiteFlowStageExecutorSpec.dftExecution(
            .init(
                stageID: "dft.atpg",
                operation: .atpg,
                requestPath: "inputs/dft-atpg.json"
            )
        )
        let registrations = try XcircuiteStageImportRegistrations.make(
            executors: [layoutSpec, scanInsertionSpec, atpgSpec],
            inputReader: EmptyMutationInputReader()
        )

        #expect(registrations.count == 2)
        #expect(Set(registrations.map(\.registration.key.operationID)) == [
            "layout.command",
            "dft.scan-insertion",
        ])
        #expect(registrations.allSatisfy {
            $0.registration.kind == .stageThenImport
                && $0.registration.key.domainID
                    == XcircuiteStageImportRegistrations.domainID
        })
        #expect(!registrations.contains {
            $0.registration.key.operationID == "dft.atpg"
        })

        let blockers = XcircuiteCanonicalMutationBlockerBuilder().blockers(
            for: [],
            stageThenImportRegistrations: registrations,
            registeredVerificationStageIDs: [],
            existingBlockers: []
        )
        let blockedRegistry = try XcircuiteOperationRegistry(
            stageThenImportRegistrations: registrations,
            blockers: blockers
        )
        #expect(blockers.count == registrations.count)
        #expect(registrations.allSatisfy {
            blockedRegistry.readiness(for: $0.registration.key) == .blocked
                && !blockedRegistry.isCandidateMutationExecutable(
                    $0.registration.key
                )
        })

        let verificationStageIDs = Set(registrations.flatMap {
            $0.requiredVerification.compactMap {
                $0.kind == .flowStage ? $0.stageID : nil
            }
        })
        let admittedBlockers = XcircuiteCanonicalMutationBlockerBuilder().blockers(
            for: [],
            stageThenImportRegistrations: registrations,
            registeredVerificationStageIDs: verificationStageIDs,
            existingBlockers: []
        )
        let admittedRegistry = try XcircuiteOperationRegistry(
            stageThenImportRegistrations: registrations,
            blockers: admittedBlockers
        )
        #expect(admittedBlockers.isEmpty)
        #expect(registrations.allSatisfy {
            admittedRegistry.isCandidateMutationExecutable($0.registration.key)
        })
        let snapshot = try XcircuiteActionDomainSnapshotBuilder(
            operationRegistry: admittedRegistry
        ).snapshot(
            runID: "stage-import-registry-projection",
            generatedAt: "2026-08-11T00:00:00Z"
        )
        let stageImportDomain = try #require(snapshot.domains.first {
            $0.domainID == XcircuiteStageImportRegistrations.domainID
        })
        #expect(Set(stageImportDomain.operations.map(\.operationID)) == [
            "layout.command",
            "dft.scan-insertion",
        ])
        #expect(stageImportDomain.operations.allSatisfy {
            $0.readinessState == .registered
                && $0.registrationKind == .stageThenImport
                && $0.candidateMutationExecutable
        })
    }
}

private struct EmptyMutationCompiler: XcircuiteMutationPlanCompiling {
    func compileMutationPlan(
        _ request: XcircuiteMutationPlanCompilationRequest,
        baseSnapshot: DesignReadSnapshotView
    ) async throws -> DesignMutationPlan {
        _ = request
        _ = baseSnapshot
        throw EmptyMutationCompilerError.notInvokedByRegistryTests
    }
}

private enum EmptyMutationCompilerError: Error {
    case notInvokedByRegistryTests
}

private struct EmptyActionProposer: XcircuiteCandidateActionProposalMaking {
    func proposeCandidateActions(
        for draft: XcircuitePlanningProblemDraft,
        operation: XcircuiteOperationRegistration
    ) async throws -> [XcircuitePlanningCandidateAction] {
        _ = draft
        _ = operation
        return []
    }
}

private struct EmptyMutationInputReader: XcircuiteMutationInputReading {
    func readMutationInput(
        _ binding: FlowArtifactBinding,
        maximumByteCount: UInt64
    ) async throws -> [UInt8] {
        _ = binding
        _ = maximumByteCount
        return []
    }
}

private struct FixedMutationInputReader: XcircuiteMutationInputReading {
    let payload: [UInt8]

    func readMutationInput(
        _ binding: FlowArtifactBinding,
        maximumByteCount: UInt64
    ) async throws -> [UInt8] {
        _ = binding
        guard let payloadByteCount = UInt64(exactly: payload.count),
              payloadByteCount <= maximumByteCount else {
            throw FixedMutationInputReaderError.budgetExceeded
        }
        return payload
    }
}

private enum FixedMutationInputReaderError: Error, Sendable {
    case budgetExceeded
}

private actor RegistryCompilerSnapshot: DesignReadSnapshot {
    nonisolated let revision: DesignRevisionReference
    nonisolated let parents: [DesignRevisionReference] = []
    nonisolated let stateDigest: ContentDigest
    nonisolated let designSchemaBundle: DesignSchemaBundle
    nonisolated let designSchemaBundleDigest: ContentDigest
    nonisolated let directDependencyLock: DesignDependencyLock
    nonisolated let dependencyRootDigest: ContentDigest
    nonisolated let semanticDependencyGraphDigest: ContentDigest
    nonisolated let facetRoots: [DesignFacetRoot] = []
    nonisolated let directChangeRootDigest: ContentDigest
    nonisolated let projectionSemantics: [DesignProjectionSemanticDescriptor] = []
    nonisolated let materializationBindings: DesignProjectionMaterializationBindingSet

    private var isClosed = false

    init(
        revision: DesignRevisionReference,
        schemaDigest: ContentDigest,
        dependencyDigest: ContentDigest,
        graphDigest: ContentDigest
    ) throws {
        self.revision = revision
        stateDigest = schemaDigest
        designSchemaBundle = try DesignSchemaBundle(
            members: [],
            rootDigest: schemaDigest
        )
        designSchemaBundleDigest = schemaDigest
        directDependencyLock = try DesignDependencyLock(entries: [])
        dependencyRootDigest = dependencyDigest
        semanticDependencyGraphDigest = graphDigest
        directChangeRootDigest = schemaDigest
        materializationBindings = try DesignProjectionMaterializationBindingSet(
            []
        )
    }

    func query(
        _ request: DesignQueryRequest
    ) async throws(DesignDatabaseError) -> DesignQueryPage {
        guard !isClosed else { throw .closed }
        throw .projectionUnavailable(request.family)
    }

    func close() async -> DesignSnapshotTermination {
        guard !isClosed else { return .alreadyClosed }
        isClosed = true
        return .closed
    }
}
