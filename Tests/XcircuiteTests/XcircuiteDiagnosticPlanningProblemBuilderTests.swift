import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DRCEngine
import Foundation
import LVSEngine
import Testing
import Xcircuite
import XcircuiteFlowCLISupport
import DesignFlowKernel

@Suite("Xcircuite diagnostic planning problem builder")
struct XcircuiteDiagnosticPlanningProblemBuilderTests {
    @Test func diagnosticTranslatorsProduceObjectiveOnlyDrafts() async throws {
        let drcSummaryData = try JSONEncoder().encode(makeDRCSummary())
        let drcSummaryBinding = try exactSummaryBinding(
            logicalID: "drc-summary",
            data: drcSummaryData
        )
        let drcDraft = try await XcircuiteDRCPlanningTranslator().translate(
            XcircuitePlanningTranslationContext(
                request: XcircuitePlanningProblemGenerationRequest(
                    runID: "run-drc-draft",
                    source: .drcSummary
                ),
                summaryPath: "reports/drc-summary.json",
                summaryData: drcSummaryData,
                layoutPath: "layout/top.gds",
                technologyPath: nil,
                repairHintPath: nil,
                repairHintData: nil,
                metricReportData: nil,
                actionDomainPath: "planning/action-domain.json",
                summaryArtifact: drcSummaryBinding
            )
        )
        let lvsSummaryData = try JSONEncoder().encode(makeLVSSummary())
        let lvsSummaryBinding = try exactSummaryBinding(
            logicalID: "lvs-summary",
            data: lvsSummaryData
        )
        let lvsDraft = try await XcircuiteLVSPlanningTranslator().translate(
            XcircuitePlanningTranslationContext(
                request: XcircuitePlanningProblemGenerationRequest(
                    runID: "run-lvs-draft",
                    source: .lvsSummary
                ),
                summaryPath: "reports/lvs-summary.json",
                summaryData: lvsSummaryData,
                layoutPath: "layout/top.gds",
                technologyPath: nil,
                repairHintPath: nil,
                repairHintData: nil,
                metricReportData: nil,
                actionDomainPath: "planning/action-domain.json",
                summaryArtifact: lvsSummaryBinding
            )
        )

        for draft in [drcDraft, lvsDraft] {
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
        }
        #expect(
            drcDraft.sourceReferences.first { $0.refID == "drc-summary" }?
                .artifactID == drcSummaryBinding.reference.id.description
        )
        #expect(
            lvsDraft.sourceReferences.first { $0.refID == "lvs-summary" }?
                .artifactID == lvsSummaryBinding.reference.id.description
        )
    }

    @Test func diagnosticTranslatorRejectsMissingExactSummaryArtifact() async throws {
        do {
            _ = try await XcircuiteDRCPlanningTranslator().translate(
                XcircuitePlanningTranslationContext(
                    request: XcircuitePlanningProblemGenerationRequest(
                        runID: "run-drc-missing-identity",
                        source: .drcSummary
                    ),
                    summaryPath: "reports/drc-summary.json",
                    summaryData: try JSONEncoder().encode(makeDRCSummary()),
                    layoutPath: nil,
                    technologyPath: nil,
                    repairHintPath: nil,
                    repairHintData: nil,
                    metricReportData: nil,
                    actionDomainPath: nil
                )
            )
            Issue.record("A path-only diagnostic source must not be translated.")
        } catch let error as XcircuiteExactDiagnosticSourceBindingError {
            #expect(error == .missingExactSummaryArtifact(source: .drcSummary))
        } catch {
            Issue.record("Unexpected error type: \(String(reflecting: error))")
        }
    }

    @Test func drcSummaryBecomesPlanningProblemAndRunArtifact() async throws {
        let root = try makeTemporaryRoot("drc-planning")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let artifactStore = XcircuitePlanningArtifactStore(workspaceStore: store)
        try await prepareTestRun(runID: "run-1", store: store)
        let summary = DRCRunSummaryReport(
            reportURL: nil,
            manifestURL: nil,
            summary: DRCRunSummary(
                status: "failed",
                backendID: "native",
                toolName: "Native DRC",
                topCell: "TOP",
                layoutFormat: "gds",
                passed: false,
                completed: true,
                diagnosticSummary: DRCDiagnosticSummary(infoCount: 0, warningCount: 0, errorCount: 1),
                activeViolationCount: 1,
                waivedViolationCount: 0,
                violationBuckets: [
                    DRCViolationBucketSummary(
                        ruleID: "M1.width",
                        kind: "minimumWidth",
                        layer: "M1",
                        activeCount: 1,
                        waivedCount: 0,
                        maxMeasured: 0.12,
                        required: 0.14,
                        relatedShapeIDs: ["shape-1"],
                        relatedNetIDs: ["net-vdd"],
                        suggestedFixes: ["increase_width"]
                    ),
                ],
                unusedWaiverIDs: []
            )
        )

        let problem = try XcircuiteDiagnosticPlanningProblemBuilder().makeDRCRepairProblem(
            runID: "run-1",
            summary: summary,
            summaryArtifactPath: ".xcircuite/runs/run-1/stages/007-drc/raw/drc-summary.json",
            layoutArtifactPath: ".xcircuite/runs/run-1/stages/006-layout/raw/layout.gds"
        )
        let reference = try await artifactStore.persistPlanningProblem(
            problem,
            runID: "run-1",
            projectRoot: root
        )

        #expect(problem.problemID == "run-1-drc-repair-problem")
        #expect(problem.actionDomainRefs == ["drc-signoff", "layout-edit", "lvs-signoff"])
        #expect(problem.assumptions.map(\.assumptionID) == [
            "drc-summary-current",
            "drc-action-domain-current",
        ])
        #expect(problem.riskClassifications.contains {
            $0.riskID == "drc-layout-edit-regression-risk"
                && $0.severity == "medium"
                && $0.affectedActionIDs == problem.candidateActions.map(\.actionID)
        })
        #expect(problem.objectives.map(\.target) == ["no-active-violations-for-bucket"])
        #expect(problem.objectives.first?.evidence["ruleID"] == .text("M1.width"))
        #expect(problem.objectives.first?.evidence["problemSourceOperation"] == .text("xcircuite.generate-planning-problem"))
        #expect(problem.objectives.first?.evidence["sourceEngineOperation"] == .text("drc.run-native"))
        #expect(problem.objectives.first?.evidence["symbolicGoalAtoms"] == .textList([
            "shape-size-updated",
            "artifact:layout-document",
        ]))
        #expect(!problem.candidateActions.contains {
            $0.domainID == "drc-signoff"
                && $0.operationID == "drc.diagnostic-to-repair-objective"
        })
        #expect(problem.candidateActions.contains {
            $0.domainID == "layout-edit"
                && $0.operationID == "layout.resize-shape"
                && $0.maturity == "implemented"
                && $0.parameterHints["shapeID"] == .text("shape-1")
                && $0.parameterHints["deltaMaxX"] == .scalar(0.020000000000000018)
        })
        #expect(reference.artifactID == XcircuitePlanningArtifactStore.problemArtifactID)
        #expect(reference.path == ".xcircuite/runs/run-1/planning/problem.json")
        #expect(!reference.digest.hexadecimalValue.isEmpty)
        #expect(reference.byteCount > 0)

        let ledger = try await store.loadRunLedger(runID: "run-1")
        #expect(ledger.artifacts.contains {
            $0.artifactID == XcircuitePlanningArtifactStore.problemArtifactID
                && $0.path == reference.path
        })
        let loaded = try await store.readJSON(
            XcircuiteCircuitPlanningProblem.self,
            from: reference
        )
        #expect(loaded == problem)
        try expectUnregisteredMutations(problem, problemPath: reference.path)
    }

    @Test func drcRepairHintsBecomeEngineOwnedPlanningCandidates() async throws {
        let summary = makeDRCSummary()
        let hints = makeDRCRepairHints()

        let problem = try XcircuiteDiagnosticPlanningProblemBuilder().makeDRCRepairProblem(
            runID: "run-drc-hints",
            summary: summary,
            summaryArtifactPath: ".xcircuite/runs/run-drc-hints/stages/007-drc/raw/drc-summary.json",
            layoutArtifactPath: ".xcircuite/runs/run-drc-hints/stages/006-layout/raw/layout.gds",
            layoutNetlistPath: "circuits/layout.spice",
            schematicNetlistPath: "circuits/schematic.spice",
            repairHints: hints,
            repairHintArtifactPath: ".xcircuite/runs/run-drc-hints/stages/007-drc/raw/drc-repair-hints.json"
        )

        #expect(problem.sourceRefs.contains {
            $0.refID == "drc-repair-hints"
                && $0.kind == "drc-repair-hints"
                && $0.path == ".xcircuite/runs/run-drc-hints/stages/007-drc/raw/drc-repair-hints.json"
        })
        #expect(problem.objectives.first?.sourceRefIDs == ["drc-summary", "drc-repair-hints"])
        #expect(problem.objectives.first?.evidence["sourceEngineOperation"] == .text("drc.export-repair-hints"))
        #expect(problem.objectives.first?.evidence["sourceRepairHintID"] == .text("drc-repair-0-M1-width"))
        #expect(problem.objectives.first?.evidence["repairHintConfidence"] == .text("high"))
        #expect(problem.objectives.first?.evidence["symbolicGoalAtoms"] == .textList([
            "shape-size-updated",
            "artifact:layout-document",
        ]))

        let action = try #require(problem.candidateActions.first)
        #expect(action.operationID == "layout.resize-shape")
        #expect(action.reason == "M1.width maps to layout.resize-shape.")
        #expect(action.parameterHints["sourceRepairHintID"] == .text("drc-repair-0-M1-width"))
        #expect(action.parameterHints["repairHintConfidence"] == .text("high"))
        #expect(action.parameterHints["shapeID"] == .text("shape-1"))
        #expect(action.parameterHints["deltaMaxX"] == .scalar(0.02))
        #expect(action.parameterHints["lvsInputs"] != nil)
        #expect(action.verificationGates == ["native-drc", "artifact-integrity", "native-lvs"])
        try expectUnregisteredMutations(problem, problemPath: ".xcircuite/runs/run-drc-hints/planning/problem.json")
    }

    @Test func drcRepairProblemDoesNotInventUnresolvableLayoutReference() async throws {
        let problem = try XcircuiteDiagnosticPlanningProblemBuilder().makeDRCRepairProblem(
            runID: "run-drc-missing-layout",
            summary: makeDRCSummary(),
            summaryArtifactPath: ".xcircuite/runs/run-drc-missing-layout/stages/007-drc/raw/drc-summary.json",
            layoutArtifactPath: nil
        )

        #expect(problem.initialStateRefs.contains { $0.refID == "layout-ref" } == false)
        let action = try #require(problem.candidateActions.first)
        #expect(action.requiredInputRefs.contains("layout-ref"))

        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: problem.runID,
            generatedAt: "2026-06-21T00:00:00Z"
        )
        let validation = try makeValidator().makeValidation(
            problem: problem,
            problemPath: ".xcircuite/runs/run-drc-missing-layout/planning/problem.json",
            actionDomainSnapshot: snapshot
        )

        #expect(validation.status == "invalid")
        #expect(validation.diagnostics.contains {
            $0.severity == "error"
                && $0.code == "candidate-action-required-ref-missing"
                && $0.refID == "layout-ref"
                && $0.actionID == action.actionID
        })
    }

    @Test func drcViaRepairHintPreservesRelatedViaIDsInPlanningCandidates() async throws {
        let summary = makeDRCSummary()
        let hints = DRCRepairHintReport(
            status: "ready",
            reportURL: nil,
            backendID: "native",
            topCell: "TOP",
            activeDiagnosticCount: 1,
            hintCount: 1,
            hints: [
                DRCRepairHint(
                    hintID: "drc-repair-0-via1-minimum-cut",
                    sourceDiagnosticIndex: 0,
                    operationID: "layout.add-via",
                    confidence: "medium",
                    ruleID: "via1.minimumCut",
                    kind: "minimumCut",
                    layer: "via1",
                    targetShapeIDs: ["lower", "upper", "cut-a"],
                    relatedViaIDs: ["cut-a"],
                    relatedNetIDs: ["sig"],
                    region: DRCRegion(x: 0, y: 0, width: 2, height: 2),
                    measured: 1,
                    required: 2,
                    numericParameters: [
                        "positionX": 1,
                        "positionY": 1,
                        "existingCutCount": 1,
                        "requiredCutCount": 2,
                        "missingCutCount": 1,
                    ],
                    stringParameters: [
                        "viaDefinitionID": "VIA1",
                        "cutLayer": "via1",
                        "existingCutIDs": "cut-a",
                    ],
                    verificationGates: ["native-drc", "artifact-integrity", "native-lvs"],
                    rationale: "via1.minimumCut maps to layout.add-via."
                ),
            ],
            unsupportedDiagnosticIndexes: []
        )

        let problem = try XcircuiteDiagnosticPlanningProblemBuilder().makeDRCRepairProblem(
            runID: "run-drc-via-hints",
            summary: summary,
            summaryArtifactPath: ".xcircuite/runs/run-drc-via-hints/stages/007-drc/raw/drc-summary.json",
            layoutArtifactPath: ".xcircuite/runs/run-drc-via-hints/stages/006-layout/raw/layout.gds",
            repairHints: hints,
            repairHintArtifactPath: ".xcircuite/runs/run-drc-via-hints/stages/007-drc/raw/drc-repair-hints.json"
        )

        let objective = try #require(problem.objectives.first)
        #expect(objective.evidence["relatedViaIDs"] == .textList(["cut-a"]))

        let action = try #require(problem.candidateActions.first)
        #expect(action.operationID == "layout.add-via")
        #expect(action.parameterHints["relatedViaIDs"] == .textList(["cut-a"]))
        #expect(action.parameterHints["positionX"] == .scalar(1))
        #expect(action.parameterHints["viaDefinitionID"] == .text("VIA1"))
        #expect(action.verificationGates == ["native-drc", "artifact-integrity", "native-lvs"])
        try expectUnregisteredMutations(problem, problemPath: ".xcircuite/runs/run-drc-via-hints/planning/problem.json")
    }

    @Test func drcEnclosedAreaRepairHintBecomesFillRectCandidate() async throws {
        let summary = makeDRCSummary()
        let hints = DRCRepairHintReport(
            status: "ready",
            reportURL: nil,
            backendID: "native",
            topCell: "TOP",
            activeDiagnosticCount: 1,
            hintCount: 1,
            hints: [
                DRCRepairHint(
                    hintID: "drc-repair-0-met1-enclosed-area",
                    sourceDiagnosticIndex: 0,
                    operationID: "layout.add-rect",
                    confidence: "medium",
                    ruleID: "met1.enclosedArea",
                    kind: "minimumEnclosedArea",
                    layer: "met1",
                    targetShapeIDs: ["left", "right", "bottom", "top"],
                    relatedNetIDs: [],
                    region: DRCRegion(x: 1, y: 1, width: 0.2, height: 0.2),
                    measured: 0.04,
                    required: 0.1,
                    numericParameters: [
                        "originX": 1,
                        "originY": 1,
                        "width": 0.2,
                        "height": 0.2,
                        "enclosedArea": 0.04,
                        "requiredEnclosedArea": 0.1,
                    ],
                    stringParameters: [
                        "layer": "met1",
                        "fillPurpose": "minimumEnclosedArea",
                    ],
                    verificationGates: ["native-drc", "artifact-integrity", "native-lvs"],
                    rationale: "met1.enclosedArea maps to layout.add-rect."
                ),
            ],
            unsupportedDiagnosticIndexes: []
        )

        let problem = try XcircuiteDiagnosticPlanningProblemBuilder().makeDRCRepairProblem(
            runID: "run-drc-enclosed-area-hints",
            summary: summary,
            summaryArtifactPath: ".xcircuite/runs/run-drc-enclosed-area-hints/stages/007-drc/raw/drc-summary.json",
            layoutArtifactPath: ".xcircuite/runs/run-drc-enclosed-area-hints/stages/006-layout/raw/layout.gds",
            repairHints: hints,
            repairHintArtifactPath: ".xcircuite/runs/run-drc-enclosed-area-hints/stages/007-drc/raw/drc-repair-hints.json"
        )

        let objective = try #require(problem.objectives.first)
        #expect(objective.evidence["repairHintOperationID"] == .text("layout.add-rect"))
        #expect(objective.evidence["symbolicGoalAtoms"] == .textList([
            "rect-shape-created",
            "artifact:layout-document",
        ]))

        let action = try #require(problem.candidateActions.first)
        #expect(action.operationID == "layout.add-rect")
        #expect(action.parameterHints["fillPurpose"] == .text("minimumEnclosedArea"))
        #expect(action.parameterHints["originX"] == .scalar(1))
        #expect(action.parameterHints["originY"] == .scalar(1))
        #expect(action.parameterHints["width"] == .scalar(0.2))
        #expect(action.parameterHints["height"] == .scalar(0.2))
        #expect(action.parameterHints["enclosedArea"] == .scalar(0.04))
        #expect(action.parameterHints["requiredEnclosedArea"] == .scalar(0.1))
        #expect(action.verificationGates == ["native-drc", "artifact-integrity", "native-lvs"])
        try expectUnregisteredMutations(
            problem,
            problemPath: ".xcircuite/runs/run-drc-enclosed-area-hints/planning/problem.json"
        )
    }

    @Test func drcMinimumDensityRepairHintBecomesFillRectCandidate() async throws {
        let summary = makeDRCSummary()
        let fillSide = sqrt(0.1375)
        let fillOrigin = (1.0 - fillSide) / 2.0
        let hints = DRCRepairHintReport(
            status: "ready",
            reportURL: nil,
            backendID: "native",
            topCell: "TOP",
            activeDiagnosticCount: 1,
            hintCount: 1,
            hints: [
                DRCRepairHint(
                    hintID: "drc-repair-0-met1-minimum-density",
                    sourceDiagnosticIndex: 0,
                    operationID: "layout.add-rect",
                    confidence: "medium",
                    ruleID: "met1.minimumDensity",
                    kind: "minimumDensity",
                    layer: "met1",
                    targetShapeIDs: ["sparse"],
                    relatedNetIDs: [],
                    region: DRCRegion(x: 0, y: 0, width: 1, height: 1),
                    measured: 0.0625,
                    required: 0.2,
                    numericParameters: [
                        "originX": fillOrigin,
                        "originY": fillOrigin,
                        "width": fillSide,
                        "height": fillSide,
                        "densityWindowX": 0,
                        "densityWindowY": 0,
                        "densityWindowWidth": 1,
                        "densityWindowHeight": 1,
                        "densityWindowArea": 1,
                        "measuredDensity": 0.0625,
                        "requiredDensity": 0.2,
                        "targetFillArea": 0.1375,
                    ],
                    stringParameters: [
                        "layer": "met1",
                        "fillPurpose": "minimumDensity",
                    ],
                    verificationGates: ["native-drc", "artifact-integrity", "native-lvs"],
                    rationale: "met1.minimumDensity maps to layout.add-rect."
                ),
            ],
            unsupportedDiagnosticIndexes: []
        )

        let problem = try XcircuiteDiagnosticPlanningProblemBuilder().makeDRCRepairProblem(
            runID: "run-drc-min-density-hints",
            summary: summary,
            summaryArtifactPath: ".xcircuite/runs/run-drc-min-density-hints/stages/007-drc/raw/drc-summary.json",
            layoutArtifactPath: ".xcircuite/runs/run-drc-min-density-hints/stages/006-layout/raw/layout.gds",
            repairHints: hints,
            repairHintArtifactPath: ".xcircuite/runs/run-drc-min-density-hints/stages/007-drc/raw/drc-repair-hints.json"
        )

        let objective = try #require(problem.objectives.first)
        #expect(objective.evidence["repairHintOperationID"] == .text("layout.add-rect"))
        #expect(objective.evidence["symbolicGoalAtoms"] == .textList([
            "rect-shape-created",
            "artifact:layout-document",
        ]))

        let action = try #require(problem.candidateActions.first)
        #expect(action.operationID == "layout.add-rect")
        #expect(action.parameterHints["fillPurpose"] == .text("minimumDensity"))
        #expect(action.parameterHints["originX"] == .scalar(fillOrigin))
        #expect(action.parameterHints["originY"] == .scalar(fillOrigin))
        #expect(action.parameterHints["width"] == .scalar(fillSide))
        #expect(action.parameterHints["height"] == .scalar(fillSide))
        #expect(action.parameterHints["densityWindowArea"] == .scalar(1))
        #expect(action.parameterHints["measuredDensity"] == .scalar(0.0625))
        #expect(action.parameterHints["requiredDensity"] == .scalar(0.2))
        #expect(action.parameterHints["targetFillArea"] == .scalar(0.1375))
        #expect(action.verificationGates == ["native-drc", "artifact-integrity", "native-lvs"])
        try expectUnregisteredMutations(
            problem,
            problemPath: ".xcircuite/runs/run-drc-min-density-hints/planning/problem.json"
        )
    }

    @Test func drcOverlapRepairHintCarriesExecutableTranslationVector() async throws {
        let summary = makeDRCSummary()
        let hints = DRCRepairHintReport(
            status: "ready",
            reportURL: nil,
            backendID: "native",
            topCell: "TOP",
            activeDiagnosticCount: 1,
            hintCount: 1,
            hints: [
                DRCRepairHint(
                    hintID: "drc-repair-0-met1-different-net-overlap",
                    sourceDiagnosticIndex: 0,
                    operationID: "layout.translate-shape",
                    confidence: "medium",
                    ruleID: "met1.differentNetOverlap",
                    kind: "differentNetOverlap",
                    layer: "met1",
                    targetShapeIDs: ["short-left", "short-right"],
                    relatedNetIDs: ["a", "b"],
                    region: DRCRegion(x: 0.8, y: 0.2, width: 0.2, height: 0.6),
                    measured: 0.12,
                    required: 0,
                    numericParameters: [
                        "minimumSeparationDelta": 0,
                        "deltaX": -0.2,
                        "deltaY": 0,
                        "translationDistance": 0.2,
                        "overlapWidth": 0.2,
                        "overlapHeight": 0.6,
                        "overlapArea": 0.12,
                    ],
                    stringParameters: [
                        "shapeID": "short-left",
                        "anchorShapeID": "short-right",
                        "translationAxis": "horizontal",
                        "translationReason": "overlapSeparation",
                    ],
                    verificationGates: ["native-drc", "artifact-integrity", "native-lvs"],
                    rationale: "met1.differentNetOverlap maps to layout.translate-shape."
                ),
            ],
            unsupportedDiagnosticIndexes: []
        )

        let problem = try XcircuiteDiagnosticPlanningProblemBuilder().makeDRCRepairProblem(
            runID: "run-drc-overlap-hints",
            summary: summary,
            summaryArtifactPath: ".xcircuite/runs/run-drc-overlap-hints/stages/007-drc/raw/drc-summary.json",
            layoutArtifactPath: ".xcircuite/runs/run-drc-overlap-hints/stages/006-layout/raw/layout.gds",
            repairHints: hints,
            repairHintArtifactPath: ".xcircuite/runs/run-drc-overlap-hints/stages/007-drc/raw/drc-repair-hints.json"
        )

        let objective = try #require(problem.objectives.first)
        #expect(objective.evidence["repairHintOperationID"] == .text("layout.translate-shape"))
        #expect(objective.evidence["symbolicGoalAtoms"] == .textList([
            "shape-position-updated",
            "artifact:layout-document",
        ]))

        let action = try #require(problem.candidateActions.first)
        #expect(action.operationID == "layout.translate-shape")
        #expect(action.parameterHints["shapeID"] == .text("short-left"))
        #expect(action.parameterHints["anchorShapeID"] == .text("short-right"))
        #expect(action.parameterHints["translationAxis"] == .text("horizontal"))
        #expect(action.parameterHints["translationReason"] == .text("overlapSeparation"))
        #expect(action.parameterHints["deltaX"] == .scalar(-0.2))
        #expect(action.parameterHints["deltaY"] == .scalar(0))
        #expect(action.parameterHints["translationDistance"] == .scalar(0.2))
        #expect(action.parameterHints["overlapArea"] == .scalar(0.12))
        #expect(action.verificationGates == ["native-drc", "artifact-integrity", "native-lvs"])
        try expectUnregisteredMutations(
            problem,
            problemPath: ".xcircuite/runs/run-drc-overlap-hints/planning/problem.json"
        )
    }

    @Test func lvsSummaryCreatesPolicyRepairCandidate() async throws {
        let summary = LVSRunSummaryReport(
            reportURL: nil,
            manifestURL: nil,
            summary: LVSRunSummary(
                executionStatus: .completed,
                verdict: .mismatch,
                readiness: .ready,
                blockingReasons: [],
                backendID: "native",
                toolName: "Native LVS",
                topCell: "TOP",
                layoutInputKind: "layout-gds",
                diagnosticSummary: LVSDiagnosticSummary(infoCount: 0, warningCount: 0, errorCount: 1),
                activeMismatchCount: 1,
                waivedMismatchCount: 0,
                mismatchBuckets: [
                    LVSMismatchBucketSummary(
                        ruleID: "model-mismatch",
                        category: "model-equivalence",
                        componentSignature: "M1",
                        parameterName: nil,
                        layoutModel: "nfet_01v8",
                        schematicModel: "nfet",
                        activeCount: 1,
                        waivedCount: 0,
                        layoutCount: 1,
                        schematicCount: 1,
                        layoutPorts: ["D", "G", "S"],
                        schematicPorts: ["D", "G", "S"],
                        suggestedFixes: ["review_model_equivalence_policy"]
                    ),
                ],
                extractedLayoutNetlistURL: nil,
                unusedWaiverIDs: []
            )
        )

        let problem = try XcircuiteDiagnosticPlanningProblemBuilder().makeLVSRepairProblem(
            runID: "run-2",
            summary: summary,
            summaryArtifactPath: ".xcircuite/runs/run-2/stages/008-lvs/raw/lvs-summary.json",
            layoutArtifactPath: ".xcircuite/runs/run-2/stages/006-layout/raw/layout.gds",
            schematicNetlistPath: "circuits/top.spice"
        )

        #expect(problem.problemID == "run-2-lvs-repair-problem")
        #expect(problem.actionDomainRefs == ["lvs-signoff", "layout-edit", "drc-signoff"])
        #expect(problem.assumptions.map(\.assumptionID) == [
            "lvs-summary-current",
            "lvs-action-domain-current",
        ])
        #expect(problem.riskClassifications.contains {
            $0.riskID == "lvs-policy-mutation-risk"
                && $0.severity == "high"
                && $0.requiredApprovals == ["policy-repair-approval"]
                && $0.affectedActionIDs == ["lvs-policy-1"]
        })
        #expect(problem.objectives.map(\.target) == ["layout-and-schematic-equivalent-for-bucket"])
        #expect(problem.objectives.first?.evidence["category"] == .text("model-equivalence"))
        #expect(problem.objectives.first?.evidence["problemSourceOperation"] == .text("xcircuite.generate-planning-problem"))
        #expect(problem.objectives.first?.evidence["sourceEngineOperation"] == .text("lvs.run-native"))
        #expect(problem.objectives.first?.evidence["symbolicGoalAtoms"] == .textList([
            "model-or-terminal-equivalence-policy-updated",
            "artifact:policy-artifact",
        ]))
        #expect(!problem.candidateActions.contains {
            $0.domainID == "lvs-signoff"
                && $0.operationID == "lvs.diagnostic-to-repair-objective"
        })
        #expect(problem.candidateActions.contains {
            $0.domainID == "lvs-signoff"
                && $0.operationID == "lvs.policy-repair"
                && $0.verificationGates.contains("approval-gate")
        })
        #expect(problem.constraints.contains {
            $0.constraintID == "policy-repair-approval"
                && $0.kind == "human-approval"
        })
        try expectUnregisteredMutations(problem, problemPath: ".xcircuite/runs/run-2/planning/problem.json")
    }

    @Test func lvsRepairHintsBecomeEngineOwnedPlanningCandidates() async throws {
        let summary = makeLVSPortSummary()
        let hints = makeLVSPortRepairHints()

        let problem = try XcircuiteDiagnosticPlanningProblemBuilder().makeLVSRepairProblem(
            runID: "run-lvs-hints",
            summary: summary,
            summaryArtifactPath: ".xcircuite/runs/run-lvs-hints/stages/008-lvs/raw/lvs-summary.json",
            layoutArtifactPath: ".xcircuite/runs/run-lvs-hints/stages/006-layout/raw/layout.gds",
            schematicNetlistPath: "circuits/top.spice",
            repairHints: hints,
            repairHintArtifactPath: ".xcircuite/runs/run-lvs-hints/stages/008-lvs/raw/lvs-repair-hints.json"
        )

        #expect(problem.sourceRefs.contains {
            $0.refID == "lvs-repair-hints"
                && $0.kind == "lvs-repair-hints"
                && $0.path == ".xcircuite/runs/run-lvs-hints/stages/008-lvs/raw/lvs-repair-hints.json"
        })
        #expect(problem.objectives.first?.sourceRefIDs == ["lvs-summary", "lvs-repair-hints"])
        #expect(problem.objectives.first?.target == "layout-and-schematic-equivalent-for-repair-hint")
        #expect(problem.objectives.first?.evidence["sourceEngineOperation"] == .text("lvs.export-repair-hints"))
        #expect(problem.objectives.first?.evidence["sourceRepairHintID"] == .text("lvs-repair-0-LVS_PORT_MISMATCH"))
        #expect(problem.objectives.first?.evidence["repairHintConfidence"] == .text("high"))
        #expect(problem.objectives.first?.evidence["symbolicGoalAtoms"] == .textList([
            "label-created",
            "artifact:layout-document",
        ]))

        let action = try #require(problem.candidateActions.first)
        #expect(action.domainID == "layout-edit")
        #expect(action.operationID == "layout.add-label")
        #expect(action.maturity == "implemented")
        #expect(action.reason.contains("LVS_PORT_MISMATCH maps to layout.add-label"))
        #expect(action.parameterHints["sourceRepairHintID"] == .text("lvs-repair-0-LVS_PORT_MISMATCH"))
        #expect(action.parameterHints["repairHintConfidence"] == .text("high"))
        #expect(action.parameterHints["portName"] == .text("VDD"))
        #expect(action.parameterHints["labelText"] == .text("VDD"))
        #expect(action.parameterHints["netName"] == .text("VDD"))
        #expect(action.verificationGates.contains("native-lvs"))
        #expect(action.verificationGates.contains("native-drc"))
        try expectUnregisteredMutations(problem, problemPath: ".xcircuite/runs/run-lvs-hints/planning/problem.json")
    }

    @Test func lvsParameterRepairHintBecomesNetlistParameterEditCandidate() async throws {
        let summary = makeLVSPortSummary()
        let hints = makeLVSParameterRepairHints()

        let problem = try XcircuiteDiagnosticPlanningProblemBuilder().makeLVSRepairProblem(
            runID: "run-lvs-parameter-hints",
            summary: summary,
            summaryArtifactPath: ".xcircuite/runs/run-lvs-parameter-hints/stages/008-lvs/raw/lvs-summary.json",
            layoutArtifactPath: nil,
            layoutNetlistPath: "circuits/layout.spice",
            schematicNetlistPath: "circuits/top.spice",
            repairHints: hints,
            repairHintArtifactPath: ".xcircuite/runs/run-lvs-parameter-hints/stages/008-lvs/raw/lvs-repair-hints.json"
        )

        #expect(problem.actionDomainRefs.contains("simulation-analysis"))
        #expect(problem.objectives.first?.evidence["repairHintOperationID"] == .text("simulation.set-netlist-parameters"))
        #expect(problem.objectives.first?.evidence["symbolicGoalAtoms"] == .textList([
            "edited-spice-netlist-produced",
            "parameter-edit-report-produced",
        ]))

        let action = try #require(problem.candidateActions.first)
        #expect(action.domainID == "simulation-analysis")
        #expect(action.operationID == "simulation.set-netlist-parameters")
        #expect(action.requiredInputRefs == ["layout-netlist-ref", "schematic-netlist-ref"])
        #expect(action.verificationGates == ["artifact-integrity", "native-lvs"])
        #expect(action.parameterHints["assignmentName"] == .text("M1.w"))
        #expect(action.parameterHints["assignmentValue"] == .scalar(2e-6))
        #expect(action.parameterHints["lvsEditedNetlistRole"] == .text("layout"))
        #expect(action.parameterHints["assignments"] == .parameterAssignments([
            XcircuiteParameterAssignment(name: "M1.w", value: 2e-6),
        ]))
        #expect(action.parameterHints["lvsInputs"] == .lvsInputs(
            PlanningLVSInputs(
                layoutNetlistReferenceID: "layout-netlist-ref",
                schematicNetlistReferenceID: "schematic-netlist-ref",
                topCell: "TOP"
            )
        ))
        #expect(problem.riskClassifications.contains {
            $0.riskID == "lvs-netlist-parameter-edit-risk"
                && $0.affectedActionIDs == [action.actionID]
        })
        try expectUnregisteredMutations(problem, problemPath: ".xcircuite/runs/run-lvs-parameter-hints/planning/problem.json")
    }

    @Test func lvsPortMismatchCreatesConcreteLayoutCandidates() async throws {
        let summary = makeLVSPortSummary()

        let problem = try XcircuiteDiagnosticPlanningProblemBuilder().makeLVSRepairProblem(
            runID: "run-lvs-port",
            summary: summary,
            summaryArtifactPath: ".xcircuite/runs/run-lvs-port/stages/008-lvs/raw/lvs-summary.json",
            layoutArtifactPath: ".xcircuite/runs/run-lvs-port/stages/006-layout/raw/layout.gds",
            schematicNetlistPath: "circuits/top.spice"
        )

        #expect(problem.candidateActions.contains {
            $0.domainID == "layout-edit"
                && $0.operationID == "layout.add-label"
                && $0.maturity == "implemented"
                && $0.verificationGates.contains("native-lvs")
        })
        #expect(problem.candidateActions.contains {
            $0.domainID == "layout-edit"
                && $0.operationID == "layout.add-net"
                && $0.maturity == "implemented"
        })
        #expect(!problem.candidateActions.contains {
            $0.domainID == "lvs-signoff"
                && $0.operationID == "lvs.diagnostic-to-repair-objective"
        })
        #expect(problem.objectives.first?.evidence["symbolicGoalAtoms"] == .textList([
            "label-created",
            "artifact:layout-document",
        ]))
        try expectUnregisteredMutations(problem, problemPath: ".xcircuite/runs/run-lvs-port/planning/problem.json")
    }

    @Test func drcMaximumDensityCreatesDeleteShapeCandidate() async throws {
        let summary = DRCRunSummaryReport(
            reportURL: nil,
            manifestURL: nil,
            summary: DRCRunSummary(
                status: "failed",
                backendID: "native",
                toolName: "Native DRC",
                topCell: "TOP",
                layoutFormat: "gds",
                passed: false,
                completed: true,
                diagnosticSummary: DRCDiagnosticSummary(infoCount: 0, warningCount: 0, errorCount: 1),
                activeViolationCount: 1,
                waivedViolationCount: 0,
                violationBuckets: [
                    DRCViolationBucketSummary(
                        ruleID: "M1.maximumDensity",
                        kind: "maximumDensity",
                        layer: "M1",
                        activeCount: 1,
                        waivedCount: 0,
                        maxMeasured: 0.92,
                        required: 0.80,
                        relatedShapeIDs: ["fill-shape-1"],
                        relatedNetIDs: [],
                        suggestedFixes: ["remove_excess_fill"]
                    ),
                ],
                unusedWaiverIDs: []
            )
        )

        let problem = try XcircuiteDiagnosticPlanningProblemBuilder().makeDRCRepairProblem(
            runID: "run-density",
            summary: summary,
            summaryArtifactPath: ".xcircuite/runs/run-density/stages/007-drc/raw/drc-summary.json",
            layoutArtifactPath: ".xcircuite/runs/run-density/stages/006-layout/raw/layout.gds"
        )

        #expect(problem.objectives.first?.evidence["symbolicGoalAtoms"] == .textList([
            "shape-deleted",
            "artifact:layout-document",
        ]))
        let action = try #require(problem.candidateActions.first)
        #expect(action.domainID == "layout-edit")
        #expect(action.operationID == "layout.delete-shape")
        #expect(action.maturity == "implemented")
        #expect(action.parameterHints["shapeID"] == .text("fill-shape-1"))
        #expect(action.verificationGates.contains("native-drc"))
        #expect(action.verificationGates.contains("native-lvs"))
        try expectUnregisteredMutations(problem, problemPath: ".xcircuite/runs/run-density/planning/problem.json")
    }

    @Test func drcNotchCreatesFillRectCandidate() async throws {
        let summary = DRCRunSummaryReport(
            reportURL: nil,
            manifestURL: nil,
            summary: DRCRunSummary(
                status: "failed",
                backendID: "native",
                toolName: "Native DRC",
                topCell: "TOP",
                layoutFormat: "gds",
                passed: false,
                completed: true,
                diagnosticSummary: DRCDiagnosticSummary(infoCount: 0, warningCount: 0, errorCount: 1),
                activeViolationCount: 1,
                waivedViolationCount: 0,
                violationBuckets: [
                    DRCViolationBucketSummary(
                        ruleID: "M1.notch",
                        kind: "minimumNotch",
                        layer: "M1",
                        activeCount: 1,
                        waivedCount: 0,
                        maxMeasured: 0.03,
                        required: 0.08,
                        representativeRegion: DRCRegion(x: 1.0, y: 0.0, width: 0.2, height: 2.0),
                        relatedShapeIDs: ["10000000-0000-0000-0000-000000000101"],
                        relatedNetIDs: ["net-out"],
                        suggestedFixes: ["fill notch region"]
                    ),
                ],
                unusedWaiverIDs: []
            )
        )

        let problem = try XcircuiteDiagnosticPlanningProblemBuilder().makeDRCRepairProblem(
            runID: "run-notch",
            summary: summary,
            summaryArtifactPath: ".xcircuite/runs/run-notch/stages/007-drc/raw/drc-summary.json",
            layoutArtifactPath: ".xcircuite/runs/run-notch/stages/006-layout/raw/layout.gds"
        )

        #expect(problem.objectives.first?.evidence["symbolicGoalAtoms"] == .textList([
            "rect-shape-created",
            "artifact:layout-document",
        ]))
        let action = try #require(problem.candidateActions.first)
        #expect(action.domainID == "layout-edit")
        #expect(action.operationID == "layout.add-rect")
        #expect(action.maturity == "implemented")
        #expect(action.parameterHints["shapeID"] == nil)
        #expect(action.parameterHints["originX"] == .scalar(1.0))
        #expect(action.parameterHints["originY"] == .scalar(0.0))
        #expect(action.parameterHints["width"] == .scalar(0.2))
        #expect(action.parameterHints["height"] == .scalar(2.0))
        #expect(action.verificationGates.contains("native-drc"))
        #expect(action.verificationGates.contains("native-lvs"))
        try expectUnregisteredMutations(problem, problemPath: ".xcircuite/runs/run-notch/planning/problem.json")
    }

    @Test func planningProblemPersistenceRejectsRunMismatch() async throws {
        let root = try makeTemporaryRoot("run-mismatch")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let artifactStore = XcircuitePlanningArtifactStore(workspaceStore: store)
        try await prepareTestRun(runID: "run-expected", store: store)
        let problem = XcircuiteCircuitPlanningProblem(
            problemID: "problem-1",
            runID: "run-actual",
            sourceRefs: [],
            initialStateRefs: [],
            objectives: [],
            constraints: [],
            actionDomainRefs: [],
            candidateActions: [],
            costModel: XcircuitePlanningCostModel(strategy: "none", terms: []),
            verificationGates: [],
            resumeContract: XcircuitePlanningResumeContract(
                mode: "run-ledger",
                requiredArtifacts: [],
                blockedStates: []
            )
        )

        await #expect(throws: XcircuitePlanningArtifactError.runMismatch(
            expected: "run-expected",
            actual: "run-actual"
        )) {
            try await artifactStore.persistPlanningProblem(
                problem,
                runID: "run-expected",
                projectRoot: root
            )
        }
    }

    @Test func generatePlanningProblemUsesExecutableRegistryForDRCSummary() async throws {
        let root = try makeTemporaryRoot("drc-planning-cli")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await prepareTestRun(runID: "run-1", store: store)
        let summaryPath = ".xcircuite/runs/run-1/stages/007-drc/raw/drc-summary.json"
        let layoutPath = ".xcircuite/runs/run-1/stages/006-layout/raw/layout.gds"
        try await registerJSONArtifact(
            makeDRCSummary(),
            artifactID: "drc-summary",
            path: summaryPath,
            kind: .report,
            format: .json,
            store: store,
            runID: "run-1"
        )
        let repairHintPath = ".xcircuite/runs/run-1/stages/007-drc/raw/drc-repair-hints.json"
        try await registerJSONArtifact(
            makeDRCRepairHints(),
            artifactID: "drc-repair-hints",
            path: repairHintPath,
            kind: .report,
            format: .json,
            store: store,
            runID: "run-1"
        )
        try await registerDataArtifact(
            Data("GDS payload\n".utf8),
            artifactID: "layout-gds",
            path: layoutPath,
            kind: .layout,
            format: .gdsii,
            store: store,
            runID: "run-1"
        )

        let registration = XcircuiteMutationRegistration(
            domainID: "layout-edit",
            operationID: "layout.resize-shape",
            handlerVersion: "fixture-v1",
            handlerIdentity: "fixture.layout.resize-shape",
            inputSchemaID: "fixture.layout.resize-shape.v1",
            targetFacetIDs: [try DesignFacetID(rawValue: "layout.physical")],
            requiredVerification: [],
            compiler: DRCPlanningMutationCompiler(),
            proposer: DRCPlanningActionProposer()
        )
        let operationRegistry = try XcircuiteOperationRegistry(
            mutationRegistrations: [registration]
        )
        let artifactStore = XcircuitePlanningArtifactStore(
            workspaceStore: store,
            snapshotBuilder: XcircuiteActionDomainSnapshotBuilder(
                operationRegistry: operationRegistry
            )
        )
        let result = try await XcircuitePlanningProblemGenerator(
            workspaceStore: store,
            artifactStore: artifactStore,
            operationRegistry: operationRegistry
        ).generateRepairProblem(
            request: XcircuitePlanningProblemGenerationRequest(
                runID: "run-1",
                source: .drcSummary,
                layoutArtifactID: "layout-gds",
                layoutNetlistPath: "circuits/layout.spice",
                schematicNetlistPath: "circuits/schematic.spice",
                repairHintArtifactID: "drc-repair-hints"
            ),
            projectRoot: root
        )

        #expect(result.status == "generated")
        #expect(result.runID == "run-1")
        #expect(result.source == .drcSummary)
        #expect(result.problemID == "run-1-drc-repair-problem")
        #expect(result.summaryPath == summaryPath)
        #expect(result.layoutPath == layoutPath)
        #expect(result.repairHintPath == repairHintPath)
        #expect(result.layoutNetlistPath == "circuits/layout.spice")
        #expect(result.schematicNetlistPath == "circuits/schematic.spice")
        #expect(result.problemArtifact.artifactID == XcircuitePlanningArtifactStore.problemArtifactID)
        #expect(result.problemArtifact.byteCount > 0)
        #expect(result.actionDomainPath == ".xcircuite/runs/run-1/planning/action-domain-snapshot.json")

        let manifest = try await store.loadRunManifest(runID: "run-1")
        let actionDomainBinding = try #require(manifest.artifacts.first {
            $0.logicalID == XcircuitePlanningArtifactStore.actionDomainArtifactID
        })
        let actionDomainSnapshot = try await store.readJSON(
            XcircuitePlanningActionDomainSnapshot.self,
            from: actionDomainBinding
        )
        let resizeOperation = try #require(actionDomainSnapshot.domains
            .first { $0.domainID == "layout-edit" }?
            .operations
            .first { $0.operationID == "layout.resize-shape" })
        #expect(resizeOperation.candidateMutationExecutable)
        #expect(resizeOperation.handlerVersion == "fixture-v1")

        let problem = try await store.readJSON(
            XcircuiteCircuitPlanningProblem.self,
            from: result.problemArtifact
        )
        #expect(problem.sourceRefs.first?.path == summaryPath)
        #expect(problem.sourceRefs.contains {
            $0.refID == "drc-repair-hints" && $0.path == repairHintPath
        })
        #expect(problem.initialStateRefs.contains { $0.refID == "layout-ref" && $0.path == layoutPath })
        #expect(problem.initialStateRefs.contains {
            $0.refID == "layout-netlist-ref" && $0.path == "circuits/layout.spice"
        })
        #expect(problem.initialStateRefs.contains {
            $0.refID == "schematic-netlist-ref" && $0.path == "circuits/schematic.spice"
        })
        #expect(problem.objectives.map(\.target) == ["no-active-violation-for-repair-hint"])
        #expect(problem.objectives.first?.evidence["sourceRepairHintID"] == .text("drc-repair-0-M1-width"))
        #expect(problem.candidateActions.map(\.operationID) == ["layout.resize-shape"])
        #expect(problem.candidateActions.first?.parameterHints["sourceRepairHintID"] == .text("drc-repair-0-M1-width"))
        #expect(problem.candidateActions.first?.parameterHints["lvsInputs"] == .lvsInputs(
            PlanningLVSInputs(
                layoutNetlistReferenceID: "layout-netlist-ref",
                schematicNetlistReferenceID: "schematic-netlist-ref",
                topCell: "TOP"
            )
        ))
    }

    @Test func generatePlanningProblemRejectsStaleManifestArtifact() async throws {
        let root = try makeTemporaryRoot("drc-planning-stale-artifact")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let artifactStore = XcircuitePlanningArtifactStore(workspaceStore: store)
        try await prepareTestRun(runID: "run-stale", store: store)
        let summaryPath = ".xcircuite/runs/run-stale/stages/007-drc/raw/drc-summary.json"
        try await registerJSONArtifact(
            makeDRCSummary(),
            artifactID: "drc-summary",
            path: summaryPath,
            kind: .report,
            format: .json,
            store: store,
            runID: "run-stale"
        )
        try await store.writeWorkspaceText(#"{"stale":true}"#, to: summaryPath)

        do {
            _ = try await XcircuitePlanningProblemGenerator(
                workspaceStore: store,
                artifactStore: artifactStore
            ).generateRepairProblem(
                request: XcircuitePlanningProblemGenerationRequest(
                    runID: "run-stale",
                    source: .drcSummary
                ),
                projectRoot: root
            )
            Issue.record("Expected planning problem generation to reject the stale summary artifact.")
        } catch let error as XcircuitePlanningProblemGenerationError {
            guard case .artifactIntegrityFailed(let artifactID, let path, let status, _) = error else {
                Issue.record("Unexpected planning problem generation error: \(error)")
                return
            }
            #expect(artifactID == "drc-summary")
            #expect(path == summaryPath)
            #expect(status == .byteCountMismatch || status == .sha256Mismatch)
        }
    }

    @Test func artifactRegistrationPreservesDistinctBindingsAndRejectsAmbiguousPlanningInput() async throws {
        let root = try makeTemporaryRoot("drc-planning-duplicate-artifact")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let artifactStore = XcircuitePlanningArtifactStore(workspaceStore: store)
        try await prepareTestRun(runID: "run-duplicate", store: store)
        let summaryPath = ".xcircuite/runs/run-duplicate/stages/007-drc/raw/drc-summary.json"
        try await registerJSONArtifact(
            makeDRCSummary(),
            artifactID: "drc-summary",
            path: summaryPath,
            kind: .report,
            format: .json,
            store: store,
            runID: "run-duplicate"
        )

        let duplicatePath = ".xcircuite/runs/run-duplicate/stages/007-drc/raw/drc-summary-copy.json"
        try await registerJSONArtifact(
            makeDRCSummary(),
            artifactID: "drc-summary",
            path: duplicatePath,
            kind: .report,
            format: .json,
            store: store,
            runID: "run-duplicate"
        )
        let ledger = try await store.loadRunLedger(runID: "run-duplicate")
        let retained = ledger.artifacts.filter { $0.logicalID == "drc-summary" }
        #expect(retained.count == 2)
        #expect(Set(retained.map(\.path)) == Set([summaryPath, duplicatePath]))
        #expect(Set(retained.map(\.reference)).count == 1)
        #expect(Set(retained.map(\.availability)).count == 2)

        let generator = XcircuitePlanningProblemGenerator(
            workspaceStore: store,
            artifactStore: artifactStore
        )
        await #expect(throws: XcircuitePlanningProblemGenerationError.duplicateArtifactReference(
            runID: "run-duplicate",
            artifactID: "drc-summary",
            count: 2
        )) {
            try await generator.generateRepairProblem(
                request: XcircuitePlanningProblemGenerationRequest(
                    runID: "run-duplicate",
                    source: .drcSummary
                ),
                projectRoot: root
            )
        }
    }

    @Test func generatePlanningProblemCLIRejectsMissingExecutableRegistry() async throws {
        let root = try makeTemporaryRoot("lvs-planning-cli")
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await prepareTestRun(runID: "run-2", store: store)
        let summaryPath = ".xcircuite/runs/run-2/inputs/lvs-summary.json"
        let repairHintPath = ".xcircuite/runs/run-2/inputs/lvs-repair-hints.json"
        try await store.writeJSON(makeLVSSummary(), to: summaryPath)
        try await store.writeJSON(makeLVSPolicyRepairHints(), to: repairHintPath)

        await #expect(throws: XcircuitePlanningProblemGenerationError
            .noExecutableCandidateActions(source: "lvs-summary")) {
            _ = try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "generate-planning-problem",
                    "--project-root",
                    root.path(percentEncoded: false),
                    "--run-id",
                    "run-2",
                    "--source",
                    "lvs-summary",
                    "--summary-path",
                    summaryPath,
                    "--repair-hint-path",
                    repairHintPath,
                    "--schematic-netlist-path",
                    "circuits/top.spice",
                    "--pretty",
                ]
            )
        }
    }

    private func makeTemporaryRoot(_ name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "XcircuiteDiagnosticPlanningProblemBuilderTests-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func removeTemporaryRoot(_ root: URL) {
        let path = root.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else {
            return
        }

        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove temporary root: \(error)")
        }
    }

    private func makeDRCSummary() -> DRCRunSummaryReport {
        DRCRunSummaryReport(
            reportURL: nil,
            manifestURL: nil,
            summary: DRCRunSummary(
                status: "failed",
                backendID: "native",
                toolName: "Native DRC",
                topCell: "TOP",
                layoutFormat: "gds",
                passed: false,
                completed: true,
                diagnosticSummary: DRCDiagnosticSummary(infoCount: 0, warningCount: 0, errorCount: 1),
                activeViolationCount: 1,
                waivedViolationCount: 0,
                violationBuckets: [
                    DRCViolationBucketSummary(
                        ruleID: "M1.width",
                        kind: "minimumWidth",
                        layer: "M1",
                        activeCount: 1,
                        waivedCount: 0,
                        maxMeasured: 0.12,
                        required: 0.14,
                        relatedShapeIDs: ["shape-1"],
                        relatedNetIDs: ["net-vdd"],
                        suggestedFixes: ["increase_width"]
                    ),
                ],
                unusedWaiverIDs: []
            )
        )
    }

    private func makeDRCRepairHints() -> DRCRepairHintReport {
        DRCRepairHintReport(
            status: "ready",
            reportURL: nil,
            backendID: "native",
            topCell: "TOP",
            activeDiagnosticCount: 1,
            hintCount: 1,
            hints: [
                DRCRepairHint(
                    hintID: "drc-repair-0-M1-width",
                    sourceDiagnosticIndex: 0,
                    operationID: "layout.resize-shape",
                    confidence: "high",
                    ruleID: "M1.width",
                    kind: "minimumWidth",
                    layer: "M1",
                    targetShapeIDs: ["shape-1"],
                    relatedNetIDs: ["net-vdd"],
                    region: nil,
                    measured: 0.12,
                    required: 0.14,
                    numericParameters: [
                        "deltaMinX": 0,
                        "deltaMinY": 0,
                        "deltaMaxX": 0.02,
                        "deltaMaxY": 0,
                    ],
                    stringParameters: [
                        "shapeID": "shape-1",
                        "ruleID": "M1.width",
                        "kind": "minimumWidth",
                        "layer": "M1",
                    ],
                    verificationGates: ["native-drc", "artifact-integrity"],
                    rationale: "M1.width maps to layout.resize-shape."
                ),
            ],
            unsupportedDiagnosticIndexes: []
        )
    }

    private func makeLVSSummary() -> LVSRunSummaryReport {
        LVSRunSummaryReport(
            reportURL: nil,
            manifestURL: nil,
            summary: LVSRunSummary(
                executionStatus: .completed,
                verdict: .mismatch,
                readiness: .ready,
                blockingReasons: [],
                backendID: "native",
                toolName: "Native LVS",
                topCell: "TOP",
                layoutInputKind: "layout-gds",
                diagnosticSummary: LVSDiagnosticSummary(infoCount: 0, warningCount: 0, errorCount: 1),
                activeMismatchCount: 1,
                waivedMismatchCount: 0,
                mismatchBuckets: [
                    LVSMismatchBucketSummary(
                        ruleID: "model-mismatch",
                        category: "model-equivalence",
                        componentSignature: "M1",
                        parameterName: nil,
                        layoutModel: "nfet_01v8",
                        schematicModel: "nfet",
                        activeCount: 1,
                        waivedCount: 0,
                        layoutCount: 1,
                        schematicCount: 1,
                        layoutPorts: ["D", "G", "S"],
                        schematicPorts: ["D", "G", "S"],
                        suggestedFixes: ["review_model_equivalence_policy"]
                    ),
                ],
                extractedLayoutNetlistURL: nil,
                unusedWaiverIDs: []
            )
        )
    }

    private func makeLVSPortSummary() -> LVSRunSummaryReport {
        LVSRunSummaryReport(
            reportURL: nil,
            manifestURL: nil,
            summary: LVSRunSummary(
                executionStatus: .completed,
                verdict: .mismatch,
                readiness: .ready,
                blockingReasons: [],
                backendID: "native",
                toolName: "Native LVS",
                topCell: "TOP",
                layoutInputKind: "layout-gds",
                diagnosticSummary: LVSDiagnosticSummary(infoCount: 0, warningCount: 0, errorCount: 1),
                activeMismatchCount: 1,
                waivedMismatchCount: 0,
                mismatchBuckets: [
                    LVSMismatchBucketSummary(
                        ruleID: "LVS_PORT_MISMATCH",
                        category: "portMismatch",
                        componentSignature: nil,
                        parameterName: nil,
                        layoutModel: nil,
                        schematicModel: nil,
                        activeCount: 1,
                        waivedCount: 0,
                        layoutCount: nil,
                        schematicCount: nil,
                        layoutPorts: ["A", "Y"],
                        schematicPorts: ["A", "Y", "VDD"],
                        suggestedFixes: ["add_missing_layout_label"]
                    ),
                ],
                extractedLayoutNetlistURL: nil,
                unusedWaiverIDs: []
            )
        )
    }

    private func makeLVSPortRepairHints() -> LVSRepairHintReport {
        LVSRepairHintReport(
            status: "ready",
            reportURL: nil,
            backendID: "native",
            topCell: "TOP",
            activeDiagnosticCount: 1,
            hintCount: 1,
            hints: [
                LVSRepairHint(
                    hintID: "lvs-repair-0-LVS_PORT_MISMATCH",
                    sourceDiagnosticIndex: 0,
                    operationID: "layout.add-label",
                    confidence: "high",
                    ruleID: "LVS_PORT_MISMATCH",
                    category: "portMismatch",
                    componentSignature: nil,
                    parameterName: nil,
                    layoutModel: nil,
                    schematicModel: nil,
                    layoutValue: nil,
                    schematicValue: nil,
                    layoutPorts: ["A", "Y"],
                    schematicPorts: ["A", "Y", "VDD"],
                    layoutCount: nil,
                    schematicCount: nil,
                    stringParameters: [
                        "portName": "VDD",
                        "labelText": "VDD",
                        "netName": "VDD",
                    ],
                    verificationGates: ["native-lvs", "native-drc", "artifact-integrity"],
                    rationale: "LVS_PORT_MISMATCH maps to layout.add-label because the diagnostic exposes a missing schematic port."
                ),
            ],
            unsupportedDiagnosticIndexes: []
        )
    }

    private func makeLVSParameterRepairHints() -> LVSRepairHintReport {
        LVSRepairHintReport(
            status: "ready",
            reportURL: nil,
            backendID: "native",
            topCell: "TOP",
            activeDiagnosticCount: 1,
            hintCount: 1,
            hints: [
                LVSRepairHint(
                    hintID: "lvs-repair-0-LVS_PARAMETER_MISMATCH",
                    sourceDiagnosticIndex: 0,
                    operationID: "simulation.set-netlist-parameters",
                    confidence: "high",
                    ruleID: "LVS_PARAMETER_MISMATCH",
                    category: "parameterMismatch",
                    componentSignature: "mos|pmos|out,in,vdd,vdd||pmos",
                    parameterName: "w",
                    layoutModel: "pmos",
                    schematicModel: "pmos",
                    layoutValue: "1u",
                    schematicValue: "2u",
                    layoutPorts: [],
                    schematicPorts: [],
                    layoutCount: nil,
                    schematicCount: nil,
                    stringParameters: [
                        "assignmentName": "M1.w",
                        "layoutComponentName": "M1",
                        "schematicComponentName": "M1",
                        "lvsEditedNetlistRole": "layout",
                        "sourceValue": "1u",
                        "targetValue": "2u",
                    ],
                    verificationGates: ["artifact-integrity", "native-lvs"],
                    rationale: "LVS_PARAMETER_MISMATCH maps to simulation.set-netlist-parameters because the diagnostic exposes parameter M1.w and schematic target value 2u.",
                    numericParameters: ["assignmentValue": 2e-6]
                ),
            ],
            unsupportedDiagnosticIndexes: []
        )
    }

    private func makeLVSPolicyRepairHints() -> LVSRepairHintReport {
        LVSRepairHintReport(
            status: "ready",
            reportURL: nil,
            backendID: "native",
            topCell: "TOP",
            activeDiagnosticCount: 1,
            hintCount: 1,
            hints: [
                LVSRepairHint(
                    hintID: "lvs-repair-0-LVS_MODEL_MISMATCH",
                    sourceDiagnosticIndex: 0,
                    operationID: "lvs.policy-repair",
                    confidence: "medium",
                    ruleID: "LVS_MODEL_MISMATCH",
                    category: "modelMismatch",
                    componentSignature: "M1",
                    parameterName: nil,
                    layoutModel: "nfet_01v8",
                    schematicModel: "nfet",
                    layoutValue: nil,
                    schematicValue: nil,
                    layoutPorts: ["D", "G", "S"],
                    schematicPorts: ["D", "G", "S"],
                    layoutCount: 1,
                    schematicCount: 1,
                    stringParameters: [
                        "layoutModel": "nfet_01v8",
                        "schematicModel": "nfet",
                    ],
                    verificationGates: ["approval-gate", "native-lvs", "artifact-integrity"],
                    rationale: "LVS_MODEL_MISMATCH maps to lvs.policy-repair because model equivalence may need an approved policy update."
                ),
            ],
            unsupportedDiagnosticIndexes: []
        )
    }

    private func makeValidator() throws -> XcircuitePlanningProblemValidator {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "XcircuiteDiagnosticPlanningProblemBuilderTests-validator-\(UUID().uuidString)")
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        return XcircuitePlanningProblemValidator(
            workspaceStore: store,
            artifactStore: XcircuitePlanningArtifactStore(workspaceStore: store)
        )
    }

    private func registerJSONArtifact<T: Encodable & Sendable>(
        _ value: T,
        artifactID: String,
        path: String,
        kind: ArtifactKind,
        format: ArtifactFormat,
        store: XcircuiteWorkspaceStore,
        runID: String
    ) async throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        _ = try await store.persistArtifact(
            content: encoder.encode(value),
            logicalID: artifactID,
            relativePath: try ArtifactRelativePath(
                segments: path.split(separator: "/").map(String.init)
            ),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: kind,
                format: format
            ),
            runID: runID,
            producer: nil,
            mode: .replaceable
        )
    }

    private func registerDataArtifact(
        _ data: Data,
        artifactID: String,
        path: String,
        kind: ArtifactKind,
        format: ArtifactFormat,
        store: XcircuiteWorkspaceStore,
        runID: String
    ) async throws {
        _ = try await store.persistArtifact(
            content: data,
            logicalID: artifactID,
            relativePath: try ArtifactRelativePath(
                segments: path.split(separator: "/").map(String.init)
            ),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: kind,
                format: format
            ),
            runID: runID,
            producer: nil,
            mode: .replaceable
        )
    }
}

private struct DRCPlanningActionProposer: XcircuiteCandidateActionProposalMaking {
    func proposeCandidateActions(
        for draft: XcircuitePlanningProblemDraft,
        operation: XcircuiteOperationRegistration
    ) async throws -> [XcircuitePlanningCandidateAction] {
        let sourceRepairHintID = draft.objectives.first?
            .evidence["sourceRepairHintID"] ?? .text("unknown-repair-hint")
        return [
            XcircuitePlanningCandidateAction(
                actionID: "registered-layout-resize-shape",
                domainID: operation.key.domainID,
                operationID: operation.key.operationID,
                maturity: .planned,
                reason: "Use the registered layout resize mutation.",
                sourceObjectiveIDs: draft.objectives.map(\.objectiveID),
                requiredInputRefs: [
                    "layout-ref",
                    "layout-netlist-ref",
                    "schematic-netlist-ref",
                ],
                verificationGates: [
                    "artifact-integrity",
                    "native-drc",
                    "native-lvs",
                ],
                parameterHints: [
                    "sourceRepairHintID": sourceRepairHintID,
                    "lvsInputs": .lvsInputs(PlanningLVSInputs(
                        layoutNetlistReferenceID: "layout-netlist-ref",
                        schematicNetlistReferenceID: "schematic-netlist-ref",
                        topCell: "TOP"
                    )),
                ]
            ),
        ]
    }
}

private struct DRCPlanningMutationCompiler: XcircuiteMutationPlanCompiling {
    func compileMutationPlan(
        _ request: XcircuiteMutationPlanCompilationRequest,
        baseSnapshot: DesignReadSnapshotView
    ) async throws -> DesignMutationPlan {
        _ = request
        _ = baseSnapshot
        throw DRCPlanningMutationCompilerError.notInvoked
    }
}

private enum DRCPlanningMutationCompilerError: Error {
    case notInvoked
}

private func exactSummaryBinding(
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
            rootID: ArtifactRootID(rawValue: "diagnostic-planning-test-root"),
            relativePath: ArtifactRelativePath(segments: [
                "reports",
                "\(logicalID).json",
            ])
        )
    )
}

func expectUnregisteredMutations(
    _ problem: XcircuiteCircuitPlanningProblem,
    problemPath: String
) throws {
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
    #expect(!expectedIDs.isEmpty)
    #expect(validation.diagnostics.allSatisfy { $0.severity == "error" })
    let codes = ["action-domain-maturity-mismatch", "candidate-action-not-registered-mutation"]
    #expect(validation.diagnostics.count == codes.count * expectedIDs.count)
    for code in codes {
        let blocked = validation.diagnostics.filter { $0.code == code }.compactMap(\.actionID)
        #expect(blocked.sorted() == expectedIDs)
    }
}
