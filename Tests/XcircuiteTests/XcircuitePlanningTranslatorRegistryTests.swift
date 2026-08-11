import Foundation
import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Testing
@testable import Xcircuite

@Suite("Planning translator registry")
struct XcircuitePlanningTranslatorRegistryTests {
    @Test("source identity remains a single encoded token and supports extension")
    func sourceIdentityIsExtensible() throws {
        let source = XcircuitePlanningProblemSource(rawValue: "timing-diagnostic")
        let data = try JSONEncoder().encode(source)
        #expect(String(decoding: data, as: UTF8.self) == "\"timing-diagnostic\"")
        #expect(try JSONDecoder().decode(XcircuitePlanningProblemSource.self, from: data) == source)
    }

    @Test("registry resolves only explicitly registered translators")
    func registryResolutionIsExplicit() throws {
        let source = XcircuitePlanningProblemSource(rawValue: "timing-diagnostic")
        let registry = try XcircuitePlanningTranslatorRegistry(
            translators: [UnavailableTranslator(source: source)]
        )

        #expect(try registry.translator(for: source).source == source)
        do {
            _ = try registry.translator(for: .drcSummary)
            Issue.record("An unregistered source must not resolve.")
        } catch let error as XcircuitePlanningTranslatorRegistryError {
            #expect(error == .unsupportedSource(.drcSummary))
        } catch {
            Issue.record("Unexpected error type: \(String(reflecting: type(of: error)))")
        }
    }

    @Test("duplicate source registration is rejected")
    func duplicateRegistrationFails() {
        let source = XcircuitePlanningProblemSource(rawValue: "timing-diagnostic")
        do {
            _ = try XcircuitePlanningTranslatorRegistry(
                translators: [
                    UnavailableTranslator(source: source),
                    UnavailableTranslator(source: source),
                ]
            )
            Issue.record("Duplicate translator sources must not be accepted.")
        } catch let error as XcircuitePlanningTranslatorRegistryError {
            #expect(error == .duplicateSource(source))
        } catch {
            Issue.record("Unexpected error type: \(String(reflecting: type(of: error)))")
        }
    }

    @Test("default registry covers intent and every P1 diagnostic family")
    func defaultRegistryCoverageIsComplete() throws {
        let registry = try XcircuitePlanningTranslatorRegistry(
            translators: XcircuiteDefaultPlanningTranslators.make()
        )

        #expect(Set(registry.sources) == [
            .initialDesignIntent,
            .drcSummary,
            .lvsSummary,
            .pexSummary,
            .simulationDiagnostic,
            .logicDiagnostic,
            .rtlDiagnostic,
            .dftDiagnostic,
            .physicalDiagnostic,
            .timingDiagnostic,
            .electricalDiagnostic,
            .releaseDiagnostic,
        ])
    }

    @Test("normalized diagnostics retain exact artifact and diagnostic identity")
    func normalizedDiagnosticTraceabilityIsExact() async throws {
        let cases: [(
            source: XcircuitePlanningProblemSource,
            family: String,
            kind: String
        )] = [
            (.simulationDiagnostic, "simulation", "non-convergence"),
            (.logicDiagnostic, "logic", "synthesis"),
            (.rtlDiagnostic, "rtl", "cdc"),
            (.dftDiagnostic, "dft", "atpg"),
            (.physicalDiagnostic, "physical", "routing"),
            (.timingDiagnostic, "timing", "setup"),
            (.electricalDiagnostic, "electrical", "ir-drop"),
            (.releaseDiagnostic, "release", "retention"),
        ]
        let registry = try XcircuitePlanningTranslatorRegistry(
            translators: XcircuiteDefaultPlanningTranslators.make()
        )
        for value in cases {
            let artifact = XcircuitePlanningDiagnosticArtifact(
                family: value.family,
                diagnostics: [
                    .init(
                        diagnosticID: "diagnostic-1",
                        kind: value.kind,
                        code: "TEST_DIAGNOSTIC",
                        severity: "error",
                        summary: "A typed diagnostic requires resolution.",
                        objectiveKind: "resolve-diagnostic",
                        target: "design-object-1",
                        sourceObjectIDs: ["design-object-1"]
                    ),
                ],
                verificationGates: [
                    .init(
                        gateID: "candidate-verification",
                        required: true,
                        description: "Verify the exact candidate revision."
                    ),
                ]
            )
            let data = try JSONEncoder().encode(artifact)
            let binding = try diagnosticArtifactBinding(
                logicalID: "\(value.family)-diagnostic",
                data: data
            )
            let draft = try await registry.translator(for: value.source).translate(
                translationContext(
                    source: value.source,
                    data: data,
                    binding: binding
                )
            )
            let sourceReference = try #require(draft.sourceReferences.first)
            let objective = try #require(draft.objectives.first)

            #expect(sourceReference.artifactID == binding.reference.id.description)
            #expect(objective.sourceRefIDs == [sourceReference.refID])
            #expect(objective.evidence["diagnosticID"] == .text("diagnostic-1"))
            #expect(objective.suggestedActions.isEmpty)
            #expect(draft.problem.candidateActions.isEmpty)
            #expect(draft.problem.actionDomainRefs.isEmpty)
        }
    }

    @Test("unknown normalized diagnostic kind is a typed unsupported failure")
    func unknownDiagnosticKindIsRejected() async throws {
        let artifact = XcircuitePlanningDiagnosticArtifact(
            family: "timing",
            diagnostics: [
                .init(
                    diagnosticID: "diagnostic-unknown",
                    kind: "unknown-timing-kind",
                    code: "UNKNOWN",
                    severity: "error",
                    summary: "Unknown timing diagnostic.",
                    objectiveKind: "resolve-diagnostic",
                    target: "path-1"
                ),
            ],
            verificationGates: [
                .init(
                    gateID: "timing-verification",
                    required: true,
                    description: "Verify timing."
                ),
            ]
        )
        let data = try JSONEncoder().encode(artifact)
        let binding = try diagnosticArtifactBinding(
            logicalID: "timing-diagnostic",
            data: data
        )
        let translator = XcircuiteNormalizedDiagnosticPlanningTranslator(
            source: .timingDiagnostic,
            family: "timing",
            supportedDiagnosticKinds: ["setup"]
        )

        do {
            _ = try await translator.translate(
                translationContext(
                    source: .timingDiagnostic,
                    data: data,
                    binding: binding
                )
            )
            Issue.record("An unknown diagnostic kind must not be translated.")
        } catch let error as XcircuiteNormalizedDiagnosticPlanningTranslatorError {
            #expect(error == .unsupportedDiagnosticKind(
                family: "timing",
                diagnosticID: "diagnostic-unknown",
                kind: "unknown-timing-kind"
            ))
        } catch {
            Issue.record("Unexpected error type: \(String(reflecting: error))")
        }
    }

    @Test("candidate actions are projected only by a registered mutation handler")
    func candidateActionsComeFromExecutableRegistry() async throws {
        let operationKey = XcircuiteOperationKey(
            domainID: "logic-design",
            operationID: "logic.replace-rtl"
        )
        let registration = XcircuiteMutationRegistration(
            domainID: operationKey.domainID,
            operationID: operationKey.operationID,
            handlerVersion: "1.0.0",
            handlerIdentity: "tests.logic-replace-rtl",
            inputSchemaID: "logic.rtl.v1",
            targetFacetIDs: [try DesignFacetID(rawValue: "logic.rtl")],
            requiredVerification: [],
            compiler: UninvokedPlanningMutationCompiler(),
            proposer: RegisteredPlanningActionProposer()
        )
        let registry = try XcircuiteOperationRegistry(
            registrations: [],
            mutationRegistrations: [registration]
        )
        let draft = XcircuitePlanningProblemDraft(
            problem: XcircuiteCircuitPlanningProblem(
                problemID: "registry-planning-problem",
                runID: "registry-planning-run",
                sourceRefs: [],
                initialStateRefs: [],
                objectives: [
                    XcircuitePlanningObjective(
                        objectiveID: "replace-rtl",
                        kind: "replace-facet",
                        domain: "logic",
                        priority: "high",
                        sourceRefIDs: [],
                        target: "logic.rtl",
                        description: "Replace the exact RTL facet."
                    ),
                ],
                constraints: [],
                actionDomainRefs: ["fabricated-domain"],
                candidateActions: [
                    XcircuitePlanningCandidateAction(
                        actionID: "fabricated-action",
                        domainID: "fabricated-domain",
                        operationID: "fabricated-operation",
                        maturity: .implemented,
                        reason: "This translator-provided action must be removed.",
                        sourceObjectiveIDs: ["replace-rtl"],
                        requiredInputRefs: [],
                        verificationGates: []
                    ),
                ],
                costModel: XcircuitePlanningCostModel(
                    strategy: "minimize-change",
                    terms: []
                ),
                verificationGates: [],
                resumeContract: XcircuitePlanningResumeContract(
                    mode: "exact-artifact-lineage",
                    requiredArtifacts: [],
                    blockedStates: []
                )
            )
        )

        let problem = try await XcircuiteCandidateActionProposer(
            operationRegistry: registry
        ).attachExecutableActions(to: draft)

        #expect(problem.actionDomainRefs == [operationKey.domainID])
        #expect(problem.candidateActions.map(\.actionID) == ["registered-action"])
        #expect(problem.candidateActions.first?.domainID == operationKey.domainID)
        #expect(problem.candidateActions.first?.operationID == operationKey.operationID)
        #expect(problem.candidateActions.first?.maturity == .availableUnqualified)
    }
}

private func translationContext(
    source: XcircuitePlanningProblemSource,
    data: Data,
    binding: FlowArtifactBinding
) -> XcircuitePlanningTranslationContext {
    XcircuitePlanningTranslationContext(
        request: XcircuitePlanningProblemGenerationRequest(
            runID: "translator-registry-run",
            source: source
        ),
        summaryPath: "reports/\(source.rawValue).json",
        summaryData: data,
        layoutPath: nil,
        technologyPath: nil,
        repairHintPath: nil,
        repairHintData: nil,
        metricReportData: nil,
        actionDomainPath: nil,
        summaryArtifact: binding
    )
}

private func diagnosticArtifactBinding(
    logicalID: String,
    data: Data
) throws -> FlowArtifactBinding {
    let reference = try ArtifactReference(
        digest: SHA256ContentDigester().digest(data: data),
        byteCount: UInt64(data.count),
        descriptor: ArtifactDescriptor(
            role: .input,
            kind: .report,
            format: .json
        )
    )
    return try FlowArtifactBinding(
        logicalID: logicalID,
        reference: reference,
        availability: .local(
            artifactID: reference.id,
            rootID: ArtifactRootID(rawValue: "translator-registry-root"),
            relativePath: ArtifactRelativePath(segments: [
                "reports",
                "\(logicalID).json",
            ])
        )
    )
}

private struct UnavailableTranslator: XcircuitePlanningProblemTranslating {
    let source: XcircuitePlanningProblemSource

    func translate(
        _ context: XcircuitePlanningTranslationContext
    ) async throws -> XcircuitePlanningProblemDraft {
        _ = context
        throw XcircuitePlanningTranslatorRegistryError.unsupportedSource(source)
    }
}

private struct RegisteredPlanningActionProposer:
    XcircuiteCandidateActionProposalMaking
{
    func proposeCandidateActions(
        for draft: XcircuitePlanningProblemDraft,
        operation: XcircuiteOperationRegistration
    ) async throws -> [XcircuitePlanningCandidateAction] {
        [
            XcircuitePlanningCandidateAction(
                actionID: "registered-action",
                domainID: operation.key.domainID,
                operationID: operation.key.operationID,
                maturity: .planned,
                reason: "The executable registry owns this proposal.",
                sourceObjectiveIDs: draft.objectives.map(\.objectiveID),
                requiredInputRefs: [],
                verificationGates: []
            ),
        ]
    }
}

private struct UninvokedPlanningMutationCompiler:
    XcircuiteMutationPlanCompiling
{
    func compileMutationPlan(
        _ request: XcircuiteMutationPlanCompilationRequest,
        baseSnapshot: DesignReadSnapshotView
    ) async throws -> DesignMutationPlan {
        _ = request
        _ = baseSnapshot
        throw UninvokedPlanningMutationCompilerError.notInvoked
    }
}

private enum UninvokedPlanningMutationCompilerError: Error {
    case notInvoked
}
