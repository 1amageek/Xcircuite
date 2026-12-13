import Foundation
import CircuiteFoundation
import CircuiteFoundationCrypto
import PEXEngine
import Testing
@testable import Xcircuite
import XcircuiteFlowCLISupport
import DesignFlowKernel

@Suite("Xcircuite diagnostic planning problem builder PEX")
struct XcircuiteDiagnosticPlanningProblemBuilderPEXTests {
    @Test func pexTranslatorProducesObjectiveOnlyDraft() async throws {
        let summaryData = try JSONEncoder().encode(makePEXSummary())
        let summaryBinding = try exactPEXSummaryBinding(data: summaryData)
        let draft = try await XcircuitePEXPlanningTranslator().translate(
            XcircuitePlanningTranslationContext(
                request: XcircuitePlanningProblemGenerationRequest(
                    runID: "run-pex-draft",
                    source: .pexSummary
                ),
                summaryPath: "reports/pex-summary.json",
                summaryData: summaryData,
                layoutPath: "layout/top.gds",
                technologyPath: "pdk/technology.json",
                repairHintPath: nil,
                repairHintData: nil,
                metricReportData: nil,
                actionDomainPath: "planning/action-domain.json",
                summaryArtifact: summaryBinding
            )
        )

        #expect(!draft.objectives.isEmpty)
        #expect(!draft.constraints.isEmpty)
        #expect(draft.problem.candidateActions.isEmpty)
        #expect(draft.problem.actionDomainRefs.isEmpty)
        #expect(!draft.problem.riskClassifications.isEmpty)
        let risksAreObjectiveOnly = draft.problem.riskClassifications.allSatisfy {
            $0.affectedActionIDs.isEmpty
        }
        #expect(risksAreObjectiveOnly)
        #expect(!draft.problem.verificationGates.isEmpty)
        #expect(
            draft.sourceReferences.first { $0.refID == "pex-summary" }?
                .artifactID == summaryBinding.reference.id.description
        )
    }

    @Test func pexSummaryCreatesMetricRecoveryProblem() async throws {
        let summary = makePEXSummary()
        let metricReport = try makePostLayoutMetricReport()

        let problem = try XcircuiteDiagnosticPlanningProblemBuilder().makePEXRecoveryProblem(
            runID: "run-3",
            summary: summary,
            summaryArtifactPath: ".xcircuite/runs/run-3/stages/009-pex/raw/pex-summary.json",
            layoutArtifactPath: ".xcircuite/runs/run-3/stages/006-layout/raw/layout.gds",
            sourceNetlistPath: "circuits/top.postpex.spice",
            technologyArtifactPath: "tech/pex-technology.json",
            metricReportPath: "reports/post-layout-metrics.json",
            metricReport: metricReport
        )

        #expect(problem.problemID == "run-3-pex-recovery-problem")
        #expect(problem.actionDomainRefs == [
            "pex-extraction",
            "simulation-analysis",
            "layout-edit",
            "drc-signoff",
            "lvs-signoff",
        ])
        #expect(problem.sourceRefs.first?.metadata["pexRunID"] == .text("pex-run-1"))
        #expect(problem.initialStateRefs.contains {
            $0.refID == "source-netlist-ref" && $0.path == "circuits/top.postpex.spice"
        })
        #expect(problem.initialStateRefs.contains {
            $0.refID == "pex-technology-ref" && $0.path == "tech/pex-technology.json"
        })
        #expect(problem.sourceRefs.contains {
            $0.refID == "post-layout-metric-report" && $0.path == "reports/post-layout-metrics.json"
        })
        #expect(!problem.initialStateRefs.contains {
            $0.refID == "post-layout-metric-report"
        })
        let metricRef = try #require(problem.sourceRefs.first {
            $0.refID == "post-layout-metric-report"
        })
        #expect(metricRef.metadata["gateStatus"] == .text("failed"))
        #expect(metricRef.metadata["gateViolationCount"] == .scalar(1))
        #expect(problem.objectives.contains {
            $0.target == "reduce-parasitic-hotspot"
                && $0.evidence["netName"] == .text("OUT")
                && $0.currentValue == .scalar(3.0e-12)
        })
        #expect(problem.objectives.contains {
            $0.target == "resolve-pex-summary-diagnostic"
                && $0.evidence["code"] == .text("PEX_WARN_COUPLING")
        })
        #expect(problem.objectives.contains {
            $0.target == "post-layout-metric-gate-passed"
                && $0.sourceRefIDs == ["post-layout-metric-report"]
                && $0.currentValue == .text("failed")
                && $0.requiredValue == .text("passed")
        })
        #expect(problem.objectives.contains {
            $0.target == "reduce-post-layout-waveform-delta"
                && $0.evidence["variableName"] == .text("vout")
                && $0.currentValue == .scalar(0.30)
                && $0.unit == "ratio"
        })
        #expect(problem.objectives.contains {
            $0.target == "restore-required-post-layout-variable"
                && $0.evidence["variableName"] == .text("clk")
                && $0.evidence["present"] == .boolean(false)
        })
        #expect(problem.objectives.contains {
            $0.target == "recover-post-layout-oscillation-metric"
                && $0.evidence["variableName"] == .text("vout")
                && $0.evidence["frequencyRelativeDelta"] == .scalar(0.18)
        })
        #expect(problem.candidateActions.contains {
            $0.domainID == "pex-extraction"
                && $0.operationID == "pex.metric-recovery-objective"
                && $0.maturity == "implemented"
                && $0.requiredInputRefs.contains("post-layout-metric-report")
                && $0.requiredInputRefs.contains("pex-technology-ref")
        })
        #expect(problem.candidateActions.contains {
            guard case .pexInputs(let inputs) = $0.parameterHints["pexInputs"] else {
                return false
            }
            return inputs.technologyReferenceID == "pex-technology-ref"
                && inputs.backendID == "magic"
        })
        #expect(problem.candidateActions.contains {
            $0.domainID == "simulation-analysis"
                && $0.operationID == "simulation.metric-improvement-objective"
                && $0.maturity == "implemented"
                && $0.requiredInputRefs == ["post-layout-metric-report", "source-netlist-ref"]
                && $0.verificationGates.contains("simulation-metric-gate")
        })
        #expect(problem.constraints.contains {
            $0.constraintID == "post-layout-metric-must-pass"
        })
        #expect(problem.verificationGates.contains {
            $0.gateID == "simulation-metric-gate" && $0.required
        })
        try await expectUnregisteredMutations(problem, problemPath: ".xcircuite/runs/run-3/planning/problem.json")
    }

    @Test func translateRetainedPEXMetricsButRefuseExecutionWithoutRegisteredMutations() async throws {
        let root = try makeTemporaryRoot("pex-planning-cli")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.ensureWorkspace()
        try await prepareTestRun(runID: "run-3", store: store)
        let summaryPath = ".xcircuite/runs/run-3/stages/009-pex/raw/pex-summary.json"
        let layoutPath = ".xcircuite/runs/run-3/stages/006-layout/raw/layout.gds"
        let technologyPath = "tech/pex-technology.json"
        try await registerJSONArtifact(
            makePEXSummary(),
            artifactID: "pex-summary",
            path: summaryPath,
            kind: .report,
            format: .json,
            root: root,
            runID: "run-3"
        )
        try await registerDataArtifact(
            Data("GDS payload\n".utf8),
            artifactID: "layout-gds",
            path: layoutPath,
            kind: .layout,
            format: .gdsii,
            root: root,
            runID: "run-3"
        )
        try await registerDataArtifact(
            Data(#"{"processName":"test_process","stack":[],"logicalToPhysicalLayerMap":{},"vias":[],"defaultExtractionRules":{"reductionPolicy":"none"},"backendHints":{}}"#.utf8),
            artifactID: "pex-technology",
            path: technologyPath,
            kind: .technology,
            format: .json,
            root: root,
            runID: "run-3"
        )
        try FileManager.default.createDirectory(
            at: root.appending(path: "reports"),
            withIntermediateDirectories: true
        )
        let metricReportURL = root.appending(path: "reports/post-layout-metrics.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(try makePostLayoutMetricReport()).write(to: metricReportURL, options: .atomic)

        let manifest = try await store.loadRunManifest(runID: "run-3")
        let summary = try #require(manifest.artifacts.first { $0.logicalID == "pex-summary" })
        let layout = try #require(manifest.artifacts.first { $0.logicalID == "layout-gds" })
        let technology = try #require(manifest.artifacts.first { $0.logicalID == "pex-technology" })
        let summaryData = try await store.verifiedData(for: summary)
        let metrics = try Data(contentsOf: metricReportURL)
        let request = XcircuitePlanningProblemGenerationRequest(
            runID: "run-3", source: .pexSummary, sourceNetlistPath: "circuits/top.postpex.spice",
            metricReportPath: "reports/post-layout-metrics.json"
        )
        let draft = try await XcircuitePEXPlanningTranslator().translate(
            XcircuitePlanningTranslationContext(
                request: request, summaryPath: summary.path, summaryData: summaryData,
                layoutPath: layout.path, technologyPath: technology.path, repairHintPath: nil,
                repairHintData: nil, metricReportData: metrics, actionDomainPath: nil,
                summaryArtifact: summary
            )
        )
        let problem = draft.problem
        #expect(problem.problemID == "run-3-pex-recovery-problem")
        #expect(problem.sourceRefs.first?.artifactID == summary.reference.id.description)
        #expect(problem.candidateActions.isEmpty)
        #expect(problem.initialStateRefs.contains { $0.path == request.sourceNetlistPath })
        #expect(problem.sourceRefs.contains {
            $0.refID == "post-layout-metric-report" && $0.path == request.metricReportPath
        })
        #expect(problem.sourceRefs.first?.path == summaryPath)
        #expect(problem.initialStateRefs.contains {
            $0.refID == "layout-ref" && $0.path == layoutPath
        })
        #expect(problem.initialStateRefs.contains {
            $0.refID == "pex-technology-ref" && $0.path == technologyPath
        })
        #expect(problem.objectives.contains {
            $0.target == "reduce-parasitic-hotspot" && $0.evidence["netName"] == .text("OUT")
        })
        #expect(problem.objectives.contains {
            $0.target == "post-layout-metric-gate-passed"
                && $0.currentValue == .text("failed")
        })
        #expect(problem.objectives.contains {
            $0.target == "reduce-post-layout-waveform-delta"
                && $0.evidence["variableName"] == .text("vout")
        })

        await #expect(throws: XcircuitePlanningProblemGenerationError.noExecutableCandidateActions(
            source: "pex-summary"
        )) {
            _ = try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "generate-planning-problem",
                    "--project-root",
                    root.path(percentEncoded: false),
                    "--run-id",
                    "run-3",
                    "--source",
                    "pex-summary",
                    "--layout-artifact-id",
                    "layout-gds",
                    "--source-netlist-path",
                    "circuits/top.postpex.spice",
                    "--technology-artifact-id",
                    "pex-technology",
                    "--metric-report-path",
                    "reports/post-layout-metrics.json",
                ]
            )
        }
        let after = try await store.loadRunManifest(runID: "run-3")
        #expect(after.artifacts == manifest.artifacts)
    }

    @Test func generatePlanningProblemRejectsMissingExplicitMetricReport() async throws {
        let root = try makeTemporaryRoot("pex-planning-missing-metric-report")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.ensureWorkspace()
        try await prepareTestRun(runID: "run-missing-metric", store: store)
        let summaryPath = ".xcircuite/runs/run-missing-metric/stages/009-pex/raw/pex-summary.json"
        try await registerJSONArtifact(
            makePEXSummary(),
            artifactID: "pex-summary",
            path: summaryPath,
            kind: .report,
            format: .json,
            root: root,
            runID: "run-missing-metric"
        )

        await #expect(throws: XcircuitePlanningProblemGenerationError.explicitPathNotFound(
            path: "reports/missing-post-layout-metrics.json"
        )) {
            _ = try await XcircuitePlanningProblemGenerator(
                workspaceStore: store,
                artifactStore: XcircuitePlanningArtifactStore(workspaceStore: store)
            ).generateRepairProblem(
                request: XcircuitePlanningProblemGenerationRequest(
                    runID: "run-missing-metric",
                    source: .pexSummary,
                    metricReportPath: "reports/missing-post-layout-metrics.json"
                ),
                projectRoot: root
            )
        }
    }

    private func makeTemporaryRoot(_ name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "XcircuiteDiagnosticPlanningProblemBuilderPEXTests-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func removeTemporaryRoot(_ root: URL) {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {}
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

    private func expectUnregisteredMutations(
        _ problem: XcircuiteCircuitPlanningProblem,
        problemPath: String
    ) async throws {
        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: problem.runID,
            generatedAt: "2026-06-21T00:00:00Z"
        )
        let store = try XcircuiteWorkspaceStore(projectRoot: FileManager.default.temporaryDirectory)
        let validation = XcircuitePlanningProblemValidator(
            workspaceStore: store,
            artifactStore: XcircuitePlanningArtifactStore(workspaceStore: store)
        ).makeValidation(
            problem: problem,
            problemPath: problemPath,
            actionDomainSnapshot: snapshot
        )
        #expect(validation.status == "invalid")
        let expectedIDs = problem.candidateActions.map(\.actionID).sorted()
        let codes = ["action-domain-maturity-mismatch", "candidate-action-not-registered-mutation"]
        #expect(validation.diagnostics.count == codes.count * expectedIDs.count)
        for code in codes {
            let blocked = validation.diagnostics.filter { $0.code == code }.compactMap(\.actionID)
            #expect(blocked.sorted() == expectedIDs)
        }
    }

    private func registerJSONArtifact<T: Encodable>(
        _ value: T,
        artifactID: String,
        path: String,
        kind: ArtifactKind,
        format: ArtifactFormat,
        root: URL,
        runID: String
    ) async throws {
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let binding = try await store.persistProjectArtifact(
            content: encoder.encode(value),
            logicalID: artifactID,
            relativePath: try artifactRelativePath(path),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: kind,
                format: format
            ),
            producer: nil,
            mode: .replaceable
        )
        try await retainArtifactBinding(binding, runID: runID, store: store)
    }

    private func registerDataArtifact(
        _ data: Data,
        artifactID: String,
        path: String,
        kind: ArtifactKind,
        format: ArtifactFormat,
        root: URL,
        runID: String
    ) async throws {
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let binding = try await store.persistProjectArtifact(
            content: data,
            logicalID: artifactID,
            relativePath: try artifactRelativePath(path),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: kind,
                format: format
            ),
            producer: nil,
            mode: .replaceable
        )
        try await retainArtifactBinding(binding, runID: runID, store: store)
    }

    private func retainArtifactBinding(
        _ binding: FlowArtifactBinding,
        runID: String,
        store: XcircuiteWorkspaceStore
    ) async throws {
        var ledger = try await store.loadRunLedger(runID: runID)
        ledger.artifacts.append(binding)
        let manifest = ledger.runManifest
        ledger.runManifest = try FlowRunManifest(
            runID: manifest.runID,
            status: manifest.status,
            revision: manifest.revision + 1,
            actor: manifest.actor,
            intent: manifest.intent,
            parentRunID: manifest.parentRunID,
            createdAt: manifest.createdAt,
            updatedAt: max(Date(), manifest.updatedAt),
            startedAt: manifest.startedAt,
            finishedAt: manifest.finishedAt,
            artifacts: ledger.artifacts
        )
        _ = try await store.saveRunLedger(ledger)
    }

    private func artifactRelativePath(_ path: String) throws -> ArtifactRelativePath {
        try ArtifactRelativePath(
            segments: path.split(separator: "/").map(String.init)
        )
    }
}

private func exactPEXSummaryBinding(data: Data) throws -> FlowArtifactBinding {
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
        logicalID: "pex-summary",
        reference: reference,
        availability: .local(
            artifactID: reference.id,
            rootID: ArtifactRootID(rawValue: "pex-planning-test-root"),
            relativePath: ArtifactRelativePath(segments: [
                "reports",
                "pex-summary.json",
            ])
        )
    )
}
import CircuiteFoundation
