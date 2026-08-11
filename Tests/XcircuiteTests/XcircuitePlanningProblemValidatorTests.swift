import Foundation
import CircuiteFoundation
import PEXEngine
import Testing
import Xcircuite
import XcircuiteFlowCLISupport
import DesignFlowKernel

@Suite("Xcircuite planning problem validator")
struct XcircuitePlanningProblemValidatorTests {
    @Test func validatePlanningProblemCLIPersistsValidationArtifact() async throws {
        let root = try makeTemporaryRoot("planning-problem-validation-cli")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await prepareValidationRun(runID: "run-validate", store: store)
        let artifactStore = XcircuitePlanningArtifactStore(workspaceStore: store)
        let problem = makePlanningProblem(includeSymbolicGoals: true)
        let problemRef = try await artifactStore.persistPlanningProblem(
            problem,
            runID: "run-validate",
            projectRoot: root
        )

        let json = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "validate-planning-problem",
                "--project-root",
                root.path(percentEncoded: false),
                "--run-id",
                "run-validate",
                "--pretty",
            ]
        )
        let data = try #require(json.data(using: .utf8))
        let result = try JSONDecoder().decode(XcircuitePlanningProblemValidationResult.self, from: data)

        #expect(result.status == "valid")
        #expect(result.problemID == "run-validate-drc-repair-problem")
        #expect(try result.problemPath == problemRef.requireLocalRelativePath().stringValue)
        #expect(result.validation.status == "valid")
        #expect(result.validation.diagnostics == [])
        #expect(result.validation.sourceRefCount == 1)
        #expect(result.validation.initialStateRefCount == 1)
        #expect(result.validation.assumptionCount == 1)
        #expect(result.validation.riskClassificationCount == 1)
        #expect(result.validation.objectiveCount == 1)
        #expect(result.validation.candidateActionCount == 1)
        #expect(result.validation.verificationGateCount == 2)
        try await expectExactLocalBinding(
            result.validationArtifact,
            logicalID: XcircuitePlanningArtifactStore.planningProblemValidationArtifactID,
            path: ".xcircuite/runs/run-validate/planning/problem-validation.json",
            store: store
        )
        let translationAuditArtifact = try #require(result.problemTranslationAuditArtifact)
        try await expectExactLocalBinding(
            translationAuditArtifact,
            logicalID: XcircuitePlanningArtifactStore.problemTranslationAuditArtifactID,
            path: ".xcircuite/runs/run-validate/planning/problem-translation-audit.json",
            store: store
        )
        #expect(result.validation.problemTranslationAuditArtifactID == translationAuditArtifact.logicalID)
        #expect(
            try result.validation.problemTranslationAuditPath
                == translationAuditArtifact.requireLocalRelativePath().stringValue
        )
        let actionDomainArtifact = try #require(result.actionDomainSnapshotArtifact)
        try await expectExactLocalBinding(
            actionDomainArtifact,
            logicalID: XcircuitePlanningArtifactStore.actionDomainArtifactID,
            path: ".xcircuite/runs/run-validate/planning/action-domain-snapshot.json",
            store: store
        )
        #expect(
            try result.validation.actionDomainSnapshotPath
                == actionDomainArtifact.requireLocalRelativePath().stringValue
        )

        let persisted = try await store.readJSON(
            XcircuitePlanningProblemValidation.self,
            from: result.validationArtifact
        )
        #expect(persisted == result.validation)

        let manifest = try await store.loadRunLedger(runID: "run-validate").runManifest
        #expect(manifest.artifacts.contains(result.validationArtifact))
        #expect(manifest.artifacts.contains(translationAuditArtifact))
        #expect(manifest.artifacts.contains(actionDomainArtifact))
    }

    @Test func validatePlanningProblemRejectsStaleProblemArtifact() async throws {
        let root = try makeTemporaryRoot("planning-problem-validation-stale-artifact")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await prepareValidationRun(runID: "run-validate", store: store)
        let artifactStore = XcircuitePlanningArtifactStore(workspaceStore: store)
        let validator = XcircuitePlanningProblemValidator(
            workspaceStore: store,
            artifactStore: artifactStore
        )
        let problemRef = try await artifactStore.persistPlanningProblem(
            makePlanningProblem(includeSymbolicGoals: true),
            runID: "run-validate",
            projectRoot: root
        )
        try await expectExactLocalBinding(
            problemRef,
            logicalID: XcircuitePlanningArtifactStore.problemArtifactID,
            path: ".xcircuite/runs/run-validate/planning/problem.json",
            store: store
        )
        let problemPath = try problemRef.requireLocalRelativePath().stringValue
        let problemURL = root.appending(path: problemPath)
        let original = try String(contentsOf: problemURL, encoding: .utf8)
        try "\(original)\n".write(to: problemURL, atomically: true, encoding: .utf8)

        do {
            _ = try await validator.validatePlanningProblem(
                request: XcircuitePlanningProblemValidationRequest(runID: "run-validate"),
                projectRoot: root
            )
            Issue.record("Expected stale planning problem artifact rejection")
        } catch let error as XcircuitePlanningProblemValidationError {
            guard case .artifactIntegrityFailed(let path, let status, _) = error else {
                Issue.record("Unexpected validation error: \(error)")
                return
            }
            #expect(path == problemPath)
            #expect(status == .byteCountMismatch || status == .sha256Mismatch)
        }
    }

    @Test func validatePlanningProblemRecordsBlockingTranslationAuditGate() async throws {
        let root = try makeTemporaryRoot("planning-problem-validation-audit-block")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await prepareValidationRun(runID: "run-validate", store: store)
        let artifactStore = XcircuitePlanningArtifactStore(workspaceStore: store)
        var problem = makePlanningProblem(includeSymbolicGoals: true)
        problem.objectives[0].sourceRefIDs = []
        _ = try await artifactStore.persistPlanningProblem(
            problem,
            runID: "run-validate",
            projectRoot: root
        )

        let json = try await XcircuiteFlowCLICommand.run(
            arguments: [
                "validate-planning-problem",
                "--project-root",
                root.path(percentEncoded: false),
                "--run-id",
                "run-validate",
                "--pretty",
            ]
        )
        let data = try #require(json.data(using: .utf8))
        let result = try JSONDecoder().decode(XcircuitePlanningProblemValidationResult.self, from: data)

        #expect(result.status == "invalid")
        #expect(result.validation.diagnostics.contains {
            $0.severity == "error" && $0.code == "problem-translation-audit-blocking"
        })
        let auditArtifact = try #require(result.problemTranslationAuditArtifact)
        let audit = try await store.readJSON(
            XcircuiteProblemTranslationAudit.self,
            from: auditArtifact
        )
        #expect(audit.blocking == true)
        #expect(audit.diagnostics.contains { $0.code == "orphan-objective" })
    }

    @Test func generatePlanningProblemRejectsPEXRecoveryWithoutExecutableRegistry() async throws {
        let root = try makeTemporaryRoot("pex-metric-recovery-validation-cli")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await prepareTestRun(runID: "run-pex", store: store)
        let summaryPath = ".xcircuite/runs/run-pex/stages/009-pex/raw/pex-summary.json"
        let layoutPath = ".xcircuite/runs/run-pex/stages/006-layout/raw/layout.gds"
        let technologyPath = "tech/pex-technology.json"
        let metricReportPath = "reports/post-layout-metrics.json"
        try await registerJSONArtifact(
            makePEXSummary(),
            artifactID: "pex-summary",
            path: summaryPath,
            kind: .report,
            format: .json,
            workspaceStore: store,
            runID: "run-pex"
        )
        try await registerDataArtifact(
            Data("GDS payload\n".utf8),
            artifactID: "layout-gds",
            path: layoutPath,
            kind: .layout,
            format: .gdsii,
            workspaceStore: store,
            runID: "run-pex"
        )
        try await registerDataArtifact(
            Data(#"{"processName":"test_process","stack":[],"logicalToPhysicalLayerMap":{},"vias":[],"defaultExtractionRules":{"reductionPolicy":"none"},"backendHints":{}}"#.utf8),
            artifactID: "pex-technology",
            path: technologyPath,
            kind: .technology,
            format: .json,
            workspaceStore: store,
            runID: "run-pex"
        )
        let metricReportURL = root.appending(path: metricReportPath)
        try FileManager.default.createDirectory(
            at: metricReportURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let metricEncoder = JSONEncoder()
        metricEncoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try metricEncoder.encode(try makePostLayoutMetricReport()).write(
            to: metricReportURL,
            options: .atomic
        )

        await #expect(throws: XcircuitePlanningProblemGenerationError
            .noExecutableCandidateActions(source: "pex-summary")) {
            try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "generate-planning-problem",
                    "--project-root",
                    root.path(percentEncoded: false),
                    "--run-id",
                    "run-pex",
                    "--source",
                    "pex-summary",
                    "--layout-artifact-id",
                    "layout-gds",
                    "--source-netlist-path",
                    "circuits/top.postpex.spice",
                    "--technology-artifact-id",
                    "pex-technology",
                    "--metric-report-path",
                    metricReportPath,
                ]
            )
        }
    }

    @Test func validatorRejectsObjectiveWithoutSymbolicGoalAtoms() async throws {
        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "run-validate",
            generatedAt: "2026-06-21T00:00:00Z"
        )
        let validation = try makeValidator().makeValidation(
            problem: makePlanningProblem(includeSymbolicGoals: false),
            problemPath: ".xcircuite/runs/run-validate/planning/problem.json",
            actionDomainSnapshot: snapshot
        )

        #expect(validation.status == "invalid")
        #expect(validation.diagnostics.contains {
            $0.severity == "error"
                && $0.code == "objective-goal-atoms-missing"
                && $0.objectiveID == "drc-width-fixed"
        })
    }

    @Test func validatorReportsMissingActionDomainAndInputRefs() async throws {
        let snapshot = XcircuitePlanningActionDomainSnapshot(
            runID: "run-validate",
            generatedAt: "2026-06-21T00:00:00Z",
            domains: []
        )
        var problem = makePlanningProblem(includeSymbolicGoals: true)
        problem.candidateActions[0].requiredInputRefs = ["missing-layout-ref"]

        let validation = try makeValidator().makeValidation(
            problem: problem,
            problemPath: ".xcircuite/runs/run-validate/planning/problem.json",
            actionDomainSnapshot: snapshot
        )

        #expect(validation.status == "invalid")
        #expect(validation.diagnostics.contains {
            $0.code == "action-domain-ref-unsupported"
        })
        #expect(validation.diagnostics.contains {
            $0.code == "candidate-action-required-ref-missing"
                && $0.refID == "missing-layout-ref"
        })
        #expect(validation.diagnostics.contains {
            $0.code == "unsupported-action-domain"
                && $0.actionID == "layout-fix-width"
        })
    }

    @Test func validatorRejectsCandidateActionWithUndeclaredVerificationGate() async throws {
        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "run-validate",
            generatedAt: "2026-06-21T00:00:00Z"
        )
        var problem = makePlanningProblem(includeSymbolicGoals: true)
        problem.candidateActions[0].verificationGates = ["native-drc", "missing-signoff-gate"]

        let validation = try makeValidator().makeValidation(
            problem: problem,
            problemPath: ".xcircuite/runs/run-validate/planning/problem.json",
            actionDomainSnapshot: snapshot
        )

        #expect(validation.status == "invalid")
        #expect(validation.diagnostics.contains {
            $0.severity == "error"
                && $0.code == "candidate-action-gate-not-declared"
                && $0.actionID == "layout-fix-width"
                && $0.gateID == "missing-signoff-gate"
        })
    }

    @Test func validatorRejectsUnresolvedRequiredAssumptionAndHighRiskWithoutApproval() async throws {
        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "run-validate",
            generatedAt: "2026-06-21T00:00:00Z"
        )
        var problem = makePlanningProblem(includeSymbolicGoals: true)
        problem.assumptions[0].status = "unresolved"
        problem.riskClassifications[0] = XcircuitePlanningRiskClassification(
            riskID: "policy-mutation-risk",
            category: "policy-mutation",
            severity: "high",
            scope: "candidate-plan",
            description: "Policy mutation changes signoff semantics.",
            affectedObjectiveIDs: ["drc-width-fixed"],
            affectedActionIDs: ["layout-fix-width"]
        )

        let validation = try makeValidator().makeValidation(
            problem: problem,
            problemPath: ".xcircuite/runs/run-validate/planning/problem.json",
            actionDomainSnapshot: snapshot
        )

        #expect(validation.status == "invalid")
        #expect(validation.assumptionCount == 1)
        #expect(validation.riskClassificationCount == 1)
        #expect(validation.diagnostics.contains {
            $0.severity == "error"
                && $0.code == "required-assumption-unresolved"
                && $0.assumptionID == "summary-current"
        })
        #expect(validation.diagnostics.contains {
            $0.severity == "error"
                && $0.code == "high-risk-approval-missing"
                && $0.riskID == "policy-mutation-risk"
        })
    }

    @Test func validatorRejectsPEXRecoveryMaturityMismatchWhenActionDomainIsStale() async throws {
        let problem = try XcircuiteDiagnosticPlanningProblemBuilder().makePEXRecoveryProblem(
            runID: "run-pex",
            summary: makePEXSummary(),
            summaryArtifactPath: ".xcircuite/runs/run-pex/stages/009-pex/raw/pex-summary.json",
            layoutArtifactPath: ".xcircuite/runs/run-pex/stages/006-layout/raw/layout.gds",
            sourceNetlistPath: "circuits/top.postpex.spice",
            technologyArtifactPath: "tech/pex-technology.json",
            metricReportPath: "reports/post-layout-metrics.json",
            metricReport: try makePostLayoutMetricReport()
        )
        var snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "run-pex",
            generatedAt: "2026-06-21T00:00:00Z"
        )
        let pexDomainIndex = try #require(snapshot.domains.firstIndex {
            $0.domainID == "pex-extraction"
        })
        let recoveryOperationIndex = try #require(snapshot.domains[pexDomainIndex].operations.firstIndex {
            $0.operationID == "pex.metric-recovery-objective"
        })
        snapshot.domains[pexDomainIndex].operations[recoveryOperationIndex].maturity = "planned"

        let validation = try makeValidator().makeValidation(
            problem: problem,
            problemPath: ".xcircuite/runs/run-pex/planning/problem.json",
            actionDomainSnapshot: snapshot
        )

        #expect(validation.status == "invalid")
        #expect(validation.diagnostics.contains {
            $0.severity == "error"
                && $0.code == "action-domain-maturity-mismatch"
                && $0.actionID == "pex-metric-recovery-1"
        })
    }

    private func makePlanningProblem(includeSymbolicGoals: Bool) -> XcircuiteCircuitPlanningProblem {
        let evidence: [String: PlanningParameterValue]
        if includeSymbolicGoals {
            evidence = [
                "symbolicGoalAtoms": .textList([
                    "rect-shape-created",
                    "artifact:layout-document",
                ]),
            ]
        } else {
            evidence = [:]
        }

        return XcircuiteCircuitPlanningProblem(
            problemID: "run-validate-drc-repair-problem",
            runID: "run-validate",
            sourceRefs: [
                XcircuitePlanningReference(
                    refID: "drc-summary",
                    kind: "drc-summary",
                    path: ".xcircuite/runs/run-validate/stages/drc/raw/drc-summary.json",
                    artifactID: "drc-summary"
                ),
            ],
            initialStateRefs: [
                XcircuitePlanningReference(
                    refID: "layout-ref",
                    kind: "layout",
                    path: ".xcircuite/runs/run-validate/stages/layout/raw/layout.gds"
                ),
            ],
            assumptions: [
                XcircuitePlanningAssumption(
                    assumptionID: "summary-current",
                    source: "test",
                    statement: "The DRC summary matches the layout state.",
                    status: "resolved",
                    confidence: 1,
                    sourceRefIDs: ["drc-summary"],
                    requiredBeforeExecution: true
                ),
            ],
            riskClassifications: [
                XcircuitePlanningRiskClassification(
                    riskID: "layout-edit-risk",
                    category: "layout-regression",
                    severity: "medium",
                    scope: "candidate-plan",
                    description: "Layout edits must preserve DRC and artifact integrity.",
                    affectedObjectiveIDs: ["drc-width-fixed"],
                    affectedActionIDs: ["layout-fix-width"],
                    mitigationActions: ["native-drc", "artifact-integrity"]
                ),
            ],
            objectives: [
                XcircuitePlanningObjective(
                    objectiveID: "drc-width-fixed",
                    kind: "satisfy",
                    domain: "drc",
                    priority: "error",
                    sourceRefIDs: ["drc-summary"],
                    target: "no-active-violations-for-bucket",
                    currentValue: .scalar(1),
                    requiredValue: .scalar(0),
                    description: "Repair DRC width violation.",
                    evidence: evidence
                ),
            ],
            constraints: [
                XcircuitePlanningConstraint(
                    constraintID: "drc-must-pass",
                    kind: "verification",
                    severity: "error",
                    description: "The repaired candidate must pass DRC.",
                    sourceRefIDs: ["drc-summary"]
                ),
            ],
            actionDomainRefs: ["layout-edit"],
            candidateActions: [
                XcircuitePlanningCandidateAction(
                    actionID: "layout-fix-width",
                    domainID: "layout-edit",
                    operationID: "layout.add-rect",
                    maturity: "implemented",
                    reason: "Use a concrete layout edit to repair width.",
                    sourceObjectiveIDs: ["drc-width-fixed"],
                    requiredInputRefs: ["layout-ref"],
                    verificationGates: ["artifact-integrity", "native-drc"],
                    parameterHints: [
                        "symbolicEffects": .textList([
                            "rect-shape-created",
                            "artifact:layout-document",
                        ]),
                    ]
                ),
            ],
            costModel: XcircuitePlanningCostModel(strategy: "minimize-risk", terms: []),
            verificationGates: [
                XcircuitePlanningVerificationGate(
                    gateID: "artifact-integrity",
                    required: true,
                    description: "Edited artifacts must be registered and hashed."
                ),
                XcircuitePlanningVerificationGate(
                    gateID: "native-drc",
                    required: true,
                    description: "The candidate must pass native DRC."
                ),
            ],
            resumeContract: XcircuitePlanningResumeContract(
                mode: "run-ledger",
                requiredArtifacts: ["planning/problem.json"],
                blockedStates: ["candidate-rejected"]
            )
        )
    }

    private func makePEXSummary() -> PEXRunSummaryReport {
        PEXRunSummaryReport(
            manifestURL: URL(filePath: "/tmp/pex-manifest.json"),
            completeness: PEXArtifactCompletenessReport(status: .complete, issues: []),
            summary: PEXRunSummary(
                runID: "pex-run-1",
                status: "success",
                backendID: "magic",
                corners: [
                    PEXCornerParasiticSummary(
                        cornerID: "tt",
                        status: "success",
                        netCount: 2,
                        elementCount: 4,
                        topNets: [
                            PEXNetParasiticSummary(
                                name: "OUT",
                                groundCapF: 2.0e-12,
                                couplingCapF: 1.0e-12,
                                resistanceOhm: 42,
                                nodeCount: 3
                            ),
                        ],
                        diagnostics: [
                            PEXRunSummaryDiagnostic(
                                severity: "warning",
                                code: "PEX_WARN_COUPLING",
                                message: "Coupling capacitance is concentrated on OUT."
                            ),
                        ]
                    ),
                ]
            )
        )
    }

    private func makePostLayoutMetricReport() throws -> PostLayoutComparisonReport {
        PostLayoutComparisonReport(
            status: "completed",
            preLayoutPointCount: 100,
            postLayoutPointCount: 100,
            sweepVariable: "time",
            comparedPointCount: 100,
            maxAbsoluteDelta: 0.15,
            maxRelativeDelta: 0.30,
            comparedVariables: [
                PostLayoutVariableComparison(
                    variableName: "vout",
                    pointCount: 100,
                    maxAbsoluteDelta: 0.15,
                    maxRelativeDelta: 0.30
                ),
            ],
            requiredPostVariables: [
                PostLayoutRequiredVariableResult(variableName: "vout", present: true),
                PostLayoutRequiredVariableResult(variableName: "clk", present: false),
            ],
            oscillationMetrics: [
                PostLayoutOscillationMetricComparison(
                    variableName: "vout",
                    preLayout: PostLayoutOscillationMetric(
                        amplitude: 1.0,
                        frequency: 1_000_000,
                        averagePeriod: 1.0e-6,
                        transitionCount: 10,
                        dutyCycle: 0.50
                    ),
                    postLayout: PostLayoutOscillationMetric(
                        amplitude: 0.82,
                        frequency: 820_000,
                        averagePeriod: 1.22e-6,
                        transitionCount: 8,
                        dutyCycle: 0.57
                    ),
                    frequencyRelativeDelta: 0.18,
                    violations: ["frequency-relative-delta"]
                ),
            ],
            missingInPostLayout: ["clk"],
            addedInPostLayout: [],
            diagnostics: ["post-layout waveform delta exceeded tolerance"],
            gateStatus: "failed",
            gateViolations: ["vout relative delta exceeded tolerance"],
            provenance: try comparisonProvenance()
        )
    }

    private func comparisonProvenance() throws -> ExecutionProvenance {
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        return try ExecutionProvenance(
            producer: ProducerIdentity(
                kind: .engine,
                identifier: "post-layout-comparison",
                version: "1.0.0"
            ),
            startedAt: timestamp,
            completedAt: timestamp
        )
    }

    private func prepareValidationRun(
        runID: String,
        store: XcircuiteWorkspaceStore
    ) async throws {
        try await prepareTestRun(runID: runID, store: store)
        var snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: runID,
            generatedAt: "2026-08-12T00:00:00Z"
        )
        var foundOperation = false
        for domainIndex in snapshot.domains.indices
        where snapshot.domains[domainIndex].domainID == "layout-edit" {
            for operationIndex in snapshot.domains[domainIndex].operations.indices
            where snapshot.domains[domainIndex].operations[operationIndex].operationID == "layout.add-rect" {
                snapshot.domains[domainIndex].operations[operationIndex].maturity = .implemented
                snapshot.domains[domainIndex].operations[operationIndex].readinessState = .behaviorallyVerified
                snapshot.domains[domainIndex].operations[operationIndex].registrationKind = .mutation
                snapshot.domains[domainIndex].operations[operationIndex].handlerVersion = "fixture-v1"
                snapshot.domains[domainIndex].operations[operationIndex].handlerIdentity = "fixture.layout.add-rect"
                snapshot.domains[domainIndex].operations[operationIndex].candidateMutationExecutable = true
                foundOperation = true
            }
        }
        guard foundOperation else {
            throw ValidationFixtureError.missingLayoutAddRectOperation
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        _ = try await store.persistArtifact(
            content: encoder.encode(snapshot),
            logicalID: XcircuitePlanningArtifactStore.actionDomainArtifactID,
            relativePath: try ArtifactRelativePath(segments: [
                ".xcircuite", "runs", runID, "planning", "action-domain-snapshot.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .other,
                format: .json
            ),
            runID: runID,
            producer: nil,
            mode: .replaceable
        )
    }

    private enum ValidationFixtureError: Error {
        case missingLayoutAddRectOperation
    }

    private func makeTemporaryRoot(_ name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "xcircuite-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func removeTemporaryRoot(_ root: URL) {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove temporary root \(root.path(percentEncoded: false)): \(error)")
        }
    }

    private func registerJSONArtifact<T: Encodable & Sendable>(
        _ value: T,
        artifactID: String,
        path: String,
        kind: ArtifactKind,
        format: ArtifactFormat,
        workspaceStore: XcircuiteWorkspaceStore,
        runID: String
    ) async throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let descriptor = ArtifactDescriptor(
            role: .input,
            kind: kind,
            format: format
        )
        let binding = try await workspaceStore.persistArtifact(
            content: encoder.encode(value),
            logicalID: artifactID,
            relativePath: try artifactRelativePath(path),
            descriptor: descriptor,
            runID: runID,
            producer: nil,
            mode: .replaceable
        )
        try await expectExactLocalBinding(
            binding,
            logicalID: artifactID,
            path: path,
            descriptor: descriptor,
            store: workspaceStore
        )
    }

    private func registerDataArtifact(
        _ data: Data,
        artifactID: String,
        path: String,
        kind: ArtifactKind,
        format: ArtifactFormat,
        workspaceStore: XcircuiteWorkspaceStore,
        runID: String
    ) async throws {
        let descriptor = ArtifactDescriptor(
            role: .input,
            kind: kind,
            format: format
        )
        let binding = try await workspaceStore.persistArtifact(
            content: data,
            logicalID: artifactID,
            relativePath: try artifactRelativePath(path),
            descriptor: descriptor,
            runID: runID,
            producer: nil,
            mode: .replaceable
        )
        try await expectExactLocalBinding(
            binding,
            logicalID: artifactID,
            path: path,
            descriptor: descriptor,
            store: workspaceStore
        )
    }

    private func artifactRelativePath(_ path: String) throws -> ArtifactRelativePath {
        try ArtifactRelativePath(
            segments: path.split(separator: "/").map(String.init)
        )
    }

    private func expectExactLocalBinding(
        _ binding: FlowArtifactBinding,
        logicalID: String,
        path: String,
        descriptor: ArtifactDescriptor = ArtifactDescriptor(
            role: .output,
            kind: .other,
            format: .json
        ),
        store: XcircuiteWorkspaceStore
    ) async throws {
        #expect(binding.logicalID == logicalID)
        #expect(binding.reference.id == binding.availability.artifactID)
        #expect(binding.reference.descriptor == descriptor)
        #expect(!binding.reference.digest.hexadecimalValue.isEmpty)
        #expect(binding.reference.byteCount > 0)

        guard case .local(let artifactID, let rootID, let relativePath) = binding.availability else {
            Issue.record("Expected local artifact availability for \(logicalID)")
            return
        }
        #expect(artifactID == binding.reference.id)
        #expect(rootID == store.artifactRootID)
        #expect(relativePath.stringValue == path)
        let integrity = try await store.verify(binding)
        #expect(integrity.isVerified)
    }

    private func makeValidator() throws -> XcircuitePlanningProblemValidator {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "xcircuite-validator-\(UUID().uuidString)")
        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: root)
        return XcircuitePlanningProblemValidator(
            workspaceStore: workspaceStore,
            artifactStore: XcircuitePlanningArtifactStore(workspaceStore: workspaceStore)
        )
    }
}
