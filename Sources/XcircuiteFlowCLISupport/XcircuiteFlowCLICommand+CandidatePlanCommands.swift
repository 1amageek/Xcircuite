import Foundation
import CircuiteFoundation
import Xcircuite
import DesignFlowKernel

extension XcircuiteFlowCLICommand {
    static func synthesizeParameterCandidatePlan(arguments: [String]) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var runID: String?
        var problemArtifactID: String?
        var problemPath: String?
        var parameterCandidatesArtifactID: String?
        var parameterCandidatesPath: String?
        var rejectedPlansArtifactID: String?
        var rejectedPlansPath: String?
        var candidateID: String?
        var rank: Int?
        var strategy = "parameter-candidate-to-netlist-edit"
        var includeRejectedCandidates = false
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--run-id":
                runID = try parser.requiredValue(after: argument)
            case "--problem-artifact-id":
                problemArtifactID = try parser.requiredValue(after: argument)
            case "--problem-path":
                problemPath = try parser.requiredValue(after: argument)
            case "--parameter-candidates-artifact-id":
                parameterCandidatesArtifactID = try parser.requiredValue(after: argument)
            case "--parameter-candidates-path":
                parameterCandidatesPath = try parser.requiredValue(after: argument)
            case "--rejected-plans-artifact-id":
                rejectedPlansArtifactID = try parser.requiredValue(after: argument)
            case "--rejected-plans-path":
                rejectedPlansPath = try parser.requiredValue(after: argument)
            case "--candidate-id":
                candidateID = try parser.requiredValue(after: argument)
            case "--rank":
                rank = try parser.requiredInt(after: argument)
            case "--strategy":
                strategy = try parser.requiredValue(after: argument)
            case "--include-rejected-candidates":
                includeRejectedCandidates = true
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return synthesizeParameterCandidatePlanHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let runID else {
            throw XcircuiteFlowCLIError.missingOption("--run-id")
        }

        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        let result = try await XcircuiteParameterCandidatePlanSynthesizer(
            workspaceStore: workspaceStore,
            artifactStore: XcircuitePlanningArtifactStore(workspaceStore: workspaceStore)
        ).synthesizeCandidatePlan(
            request: XcircuiteParameterCandidatePlanSynthesisRequest(
                runID: runID,
                problemArtifactID: problemArtifactID,
                problemPath: problemPath,
                parameterCandidatesArtifactID: parameterCandidatesArtifactID,
                parameterCandidatesPath: parameterCandidatesPath,
                rejectedPlansArtifactID: rejectedPlansArtifactID,
                rejectedPlansPath: rejectedPlansPath,
                candidateID: candidateID,
                rank: rank,
                strategy: strategy,
                includeRejectedCandidates: includeRejectedCandidates
            ),
            projectRoot: projectRoot
        )
        return try encode(result, pretty: pretty)
    }

    static func generateParameterCandidates(arguments: [String]) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var runID: String?
        var problemArtifactID: String?
        var problemPath: String?
        var rejectedPlansArtifactID: String?
        var rejectedPlansPath: String?
        var previousParameterCandidatesArtifactID: String?
        var previousParameterCandidatesPath: String?
        var metricThresholdProfileArtifactID: String?
        var metricThresholdProfilePath: String?
        var costCalibrationArtifactID: String?
        var costCalibrationPath: String?
        var paretoCandidatesArtifactID: String?
        var paretoCandidatesPath: String?
        var strategy = "bounded-midpoint-sweep"
        var maxCandidates = 9
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--run-id":
                runID = try parser.requiredValue(after: argument)
            case "--problem-artifact-id":
                problemArtifactID = try parser.requiredValue(after: argument)
            case "--problem-path":
                problemPath = try parser.requiredValue(after: argument)
            case "--rejected-plans-artifact-id":
                rejectedPlansArtifactID = try parser.requiredValue(after: argument)
            case "--rejected-plans-path":
                rejectedPlansPath = try parser.requiredValue(after: argument)
            case "--previous-parameter-candidates-artifact-id":
                previousParameterCandidatesArtifactID = try parser.requiredValue(after: argument)
            case "--previous-parameter-candidates-path":
                previousParameterCandidatesPath = try parser.requiredValue(after: argument)
            case "--metric-threshold-profile-artifact-id":
                metricThresholdProfileArtifactID = try parser.requiredValue(after: argument)
            case "--metric-threshold-profile-path":
                metricThresholdProfilePath = try parser.requiredValue(after: argument)
            case "--cost-calibration-artifact-id":
                costCalibrationArtifactID = try parser.requiredValue(after: argument)
            case "--cost-calibration-path":
                costCalibrationPath = try parser.requiredValue(after: argument)
            case "--pareto-candidates-artifact-id":
                paretoCandidatesArtifactID = try parser.requiredValue(after: argument)
            case "--pareto-candidates-path":
                paretoCandidatesPath = try parser.requiredValue(after: argument)
            case "--strategy":
                strategy = try parser.requiredValue(after: argument)
            case "--max-candidates":
                maxCandidates = try parser.requiredInt(after: argument)
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return generateParameterCandidatesHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let runID else {
            throw XcircuiteFlowCLIError.missingOption("--run-id")
        }

        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        let result = try await XcircuiteParameterCandidateGenerator(
            workspaceStore: workspaceStore,
            artifactStore: XcircuitePlanningArtifactStore(workspaceStore: workspaceStore)
        ).generateParameterCandidates(
            request: XcircuiteParameterCandidateGenerationRequest(
                runID: runID,
                problemArtifactID: problemArtifactID,
                problemPath: problemPath,
                rejectedPlansArtifactID: rejectedPlansArtifactID,
                rejectedPlansPath: rejectedPlansPath,
                previousParameterCandidatesArtifactID: previousParameterCandidatesArtifactID,
                previousParameterCandidatesPath: previousParameterCandidatesPath,
                metricThresholdProfileArtifactID: metricThresholdProfileArtifactID,
                metricThresholdProfilePath: metricThresholdProfilePath,
                costCalibrationArtifactID: costCalibrationArtifactID,
                costCalibrationPath: costCalibrationPath,
                paretoCandidatesArtifactID: paretoCandidatesArtifactID,
                paretoCandidatesPath: paretoCandidatesPath,
                strategy: strategy,
                maxCandidates: maxCandidates
            ),
            projectRoot: projectRoot
        )
        return try encode(result, pretty: pretty)
    }

    static func generateCandidatePlan(arguments: [String]) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var runID: String?
        var problemArtifactID: String?
        var problemPath: String?
        var rejectedPlansArtifactID: String?
        var rejectedPlansPath: String?
        var metricThresholdProfileArtifactID: String?
        var metricThresholdProfilePath: String?
        var costCalibrationArtifactID: String?
        var costCalibrationPath: String?
        var paretoCandidatesArtifactID: String?
        var paretoCandidatesPath: String?
        var strategy = "first-ready-action-per-objective"
        var calibrationPolicy = "disabled"
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--run-id":
                runID = try parser.requiredValue(after: argument)
            case "--problem-artifact-id":
                problemArtifactID = try parser.requiredValue(after: argument)
            case "--problem-path":
                problemPath = try parser.requiredValue(after: argument)
            case "--rejected-plans-artifact-id":
                rejectedPlansArtifactID = try parser.requiredValue(after: argument)
            case "--rejected-plans-path":
                rejectedPlansPath = try parser.requiredValue(after: argument)
            case "--metric-threshold-profile-artifact-id":
                metricThresholdProfileArtifactID = try parser.requiredValue(after: argument)
            case "--metric-threshold-profile-path":
                metricThresholdProfilePath = try parser.requiredValue(after: argument)
            case "--cost-calibration-artifact-id":
                costCalibrationArtifactID = try parser.requiredValue(after: argument)
            case "--cost-calibration-path":
                costCalibrationPath = try parser.requiredValue(after: argument)
            case "--pareto-candidates-artifact-id":
                paretoCandidatesArtifactID = try parser.requiredValue(after: argument)
            case "--pareto-candidates-path":
                paretoCandidatesPath = try parser.requiredValue(after: argument)
            case "--strategy":
                strategy = try parser.requiredValue(after: argument)
            case "--calibration-policy":
                calibrationPolicy = try parser.requiredValue(after: argument)
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return generateCandidatePlanHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let runID else {
            throw XcircuiteFlowCLIError.missingOption("--run-id")
        }

        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        let result = try await XcircuiteCandidatePlanGenerator(
            workspaceStore: workspaceStore,
            artifactStore: XcircuitePlanningArtifactStore(workspaceStore: workspaceStore)
        ).generateCandidatePlan(
            request: XcircuiteCandidatePlanGenerationRequest(
                runID: runID,
                problemArtifactID: problemArtifactID,
                problemPath: problemPath,
                rejectedPlansArtifactID: rejectedPlansArtifactID,
                rejectedPlansPath: rejectedPlansPath,
                metricThresholdProfileArtifactID: metricThresholdProfileArtifactID,
                metricThresholdProfilePath: metricThresholdProfilePath,
                costCalibrationArtifactID: costCalibrationArtifactID,
                costCalibrationPath: costCalibrationPath,
                paretoCandidatesArtifactID: paretoCandidatesArtifactID,
                paretoCandidatesPath: paretoCandidatesPath,
                strategy: strategy,
                calibrationPolicy: calibrationPolicy
            ),
            projectRoot: projectRoot
        )
        return try encode(result, pretty: pretty)
    }

    static func runSymbolicPlannerFamily(arguments: [String]) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var runID: String?
        var familyRunID = "family-run-1"
        var problemArtifactID: String?
        var problemPath: String?
        var rejectedPlansArtifactID: String?
        var rejectedPlansPath: String?
        var metricThresholdProfileArtifactID: String?
        var metricThresholdProfilePath: String?
        var costCalibrationArtifactID: String?
        var costCalibrationPath: String?
        var paretoCandidatesArtifactID: String?
        var paretoCandidatesPath: String?
        var strategies: [String] = []
        var calibrationPolicy = "disabled"
        var selectionPolicy = "prefer-ready-then-goal-coverage-then-score"
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--run-id":
                runID = try parser.requiredValue(after: argument)
            case "--family-run-id":
                familyRunID = try parser.requiredValue(after: argument)
            case "--problem-artifact-id":
                problemArtifactID = try parser.requiredValue(after: argument)
            case "--problem-path":
                problemPath = try parser.requiredValue(after: argument)
            case "--rejected-plans-artifact-id":
                rejectedPlansArtifactID = try parser.requiredValue(after: argument)
            case "--rejected-plans-path":
                rejectedPlansPath = try parser.requiredValue(after: argument)
            case "--metric-threshold-profile-artifact-id":
                metricThresholdProfileArtifactID = try parser.requiredValue(after: argument)
            case "--metric-threshold-profile-path":
                metricThresholdProfilePath = try parser.requiredValue(after: argument)
            case "--cost-calibration-artifact-id":
                costCalibrationArtifactID = try parser.requiredValue(after: argument)
            case "--cost-calibration-path":
                costCalibrationPath = try parser.requiredValue(after: argument)
            case "--pareto-candidates-artifact-id":
                paretoCandidatesArtifactID = try parser.requiredValue(after: argument)
            case "--pareto-candidates-path":
                paretoCandidatesPath = try parser.requiredValue(after: argument)
            case "--strategy":
                strategies.append(try parser.requiredValue(after: argument))
            case "--calibration-policy":
                calibrationPolicy = try parser.requiredValue(after: argument)
            case "--selection-policy":
                selectionPolicy = try parser.requiredValue(after: argument)
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return runSymbolicPlannerFamilyHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let runID else {
            throw XcircuiteFlowCLIError.missingOption("--run-id")
        }
        let requestedStrategies = strategies.isEmpty
            ? XcircuiteSymbolicPlannerFamilyRunRequest(runID: runID).strategies
            : strategies
        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        let result = try await XcircuiteCandidatePlanGenerator(
            workspaceStore: workspaceStore,
            artifactStore: XcircuitePlanningArtifactStore(workspaceStore: workspaceStore)
        ).runSymbolicPlannerFamily(
            request: XcircuiteSymbolicPlannerFamilyRunRequest(
                runID: runID,
                familyRunID: familyRunID,
                problemArtifactID: problemArtifactID,
                problemPath: problemPath,
                rejectedPlansArtifactID: rejectedPlansArtifactID,
                rejectedPlansPath: rejectedPlansPath,
                metricThresholdProfileArtifactID: metricThresholdProfileArtifactID,
                metricThresholdProfilePath: metricThresholdProfilePath,
                costCalibrationArtifactID: costCalibrationArtifactID,
                costCalibrationPath: costCalibrationPath,
                paretoCandidatesArtifactID: paretoCandidatesArtifactID,
                paretoCandidatesPath: paretoCandidatesPath,
                strategies: requestedStrategies,
                calibrationPolicy: calibrationPolicy,
                selectionPolicy: selectionPolicy
            ),
            projectRoot: projectRoot
        )
        return try encode(result, pretty: pretty)
    }

    static func verifyCandidatePlan(arguments: [String]) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var dispatchRequestURL: URL?
        var runtimeConfigURL: URL?
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--dispatch-request":
                dispatchRequestURL = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--runtime-config":
                runtimeConfigURL = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return verifyCandidatePlanHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let dispatchRequestURL else {
            throw XcircuiteFlowCLIError.missingOption("--dispatch-request")
        }
        guard let runtimeConfigURL else {
            throw XcircuiteFlowCLIError.missingOption("--runtime-config")
        }

        let dispatchRequest = try decodeJSONFile(
            XcircuiteVerificationDispatchRequest.self,
            from: dispatchRequestURL,
            option: "--dispatch-request"
        )
        let runtimeSpec = try loadValidatedJSONFile(
            from: runtimeConfigURL,
            option: "--runtime-config",
            loader: XcircuiteFlowRuntimeSpec.load(from:)
        )
        do {
            try runtimeSpec.validate(projectRoot: projectRoot)
            let workspaceStore = try XcircuiteWorkspaceStore(
                projectRoot: projectRoot
            )
            let runtime = try await runtimeSpec.makeRuntime(
                projectRoot: projectRoot
            )
            let dispatcher = try XcircuiteVerificationDispatcher(
                runner: runtime,
                artifactReader: workspaceStore
            )
            let dispatchResult = try await dispatcher.dispatch(
                dispatchRequest
            )
            let evidenceArtifact = try await XcircuiteVerificationEvidenceStore(
                workspaceStore: workspaceStore
            ).persist(
                dispatchResult.evidenceBinding,
                commitExecutionArtifact: dispatchRequest
                    .commitExecutionArtifact
            )
            return try encode(
                XcircuiteFlowCLICandidateVerificationOutput(
                    dispatchResult: dispatchResult,
                    evidenceArtifact: evidenceArtifact
                ),
                pretty: pretty
            )
        } catch let error as XcircuiteFlowCLIError {
            throw error
        } catch {
            throw XcircuiteFlowCLIError.candidateVerificationFailed(
                String(describing: error)
            )
        }
    }

    static func approveCandidatePlanRisk(arguments: [String]) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var runID: String?
        var approvalID: String?
        var reviewer: String?
        var reviewerKind = FlowRunActor.Kind.human
        var verdict = FlowApprovalRecord.Verdict.approved
        var note = ""
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--run-id":
                runID = try parser.requiredValue(after: argument)
            case "--approval-id":
                approvalID = try parser.requiredValue(after: argument)
            case "--reviewer":
                reviewer = try parser.requiredValue(after: argument)
            case "--reviewer-kind":
                let value = try parser.requiredValue(after: argument)
                guard let parsed = FlowRunActor.Kind(rawValue: value) else {
                    throw XcircuiteFlowCLIError.invalidValue(option: argument, value: value)
                }
                reviewerKind = parsed
            case "--decision":
                let value = try parser.requiredValue(after: argument)
                guard let parsed = FlowApprovalRecord.Verdict(rawValue: value) else {
                    throw XcircuiteFlowCLIError.invalidValue(option: argument, value: value)
                }
                verdict = parsed
            case "--note":
                note = try parser.requiredValue(after: argument)
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return approveCandidatePlanRiskHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let runID else {
            throw XcircuiteFlowCLIError.missingOption("--run-id")
        }
        guard let approvalID else {
            throw XcircuiteFlowCLIError.missingOption("--approval-id")
        }
        guard let reviewer else {
            throw XcircuiteFlowCLIError.missingOption("--reviewer")
        }

        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        let result = try await XcircuiteCandidatePlanRiskApprovalRecorder(
            workspaceStore: workspaceStore
        ).recordApproval(
            request: XcircuiteCandidatePlanRiskApprovalRequest(
                runID: runID,
                approvalID: approvalID,
                verdict: verdict,
                reviewer: reviewer,
                reviewerKind: reviewerKind,
                note: note
            ),
            projectRoot: projectRoot
        )
        return try encode(result, pretty: pretty)
    }

    static func executeCandidatePlan(
        arguments: [String],
        context: XcircuiteFlowCLIExecutionContext
    ) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var runID: String?
        var importSourceRunID: String?
        var candidatePlanArtifactID: String?
        var candidatePlanPath: String?
        var runtimeConfig: URL?
        var physicalRetentionIntentPath: URL?
        var actor = "xcircuite-flow"
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--run-id":
                runID = try parser.requiredValue(after: argument)
            case "--import-source-run-id":
                importSourceRunID = try parser.requiredValue(after: argument)
            case "--candidate-plan-artifact-id":
                candidatePlanArtifactID = try parser.requiredValue(after: argument)
            case "--candidate-plan-path":
                candidatePlanPath = try parser.requiredValue(after: argument)
            case "--runtime-config":
                runtimeConfig = URL(filePath: try parser.requiredValue(after: argument))
            case "--physical-retention-intent":
                physicalRetentionIntentPath = URL(filePath: try parser.requiredValue(after: argument))
            case "--actor":
                actor = try parser.requiredValue(after: argument)
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return executeCandidatePlanHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let runID else {
            throw XcircuiteFlowCLIError.missingOption("--run-id")
        }
        guard let databaseHost = context.databaseHost else {
            throw XcircuiteFlowCLIError.databaseBoundCandidateExecutionUnavailable
        }
        guard let runtimeConfig else {
            throw XcircuiteFlowCLIError.missingOption("--runtime-config")
        }
        guard candidatePlanArtifactID != nil || candidatePlanPath != nil else {
            throw XcircuiteFlowCLIError.missingOption(
                "--candidate-plan-artifact-id or --candidate-plan-path"
            )
        }
        guard !actor.isEmpty else {
            throw XcircuiteFlowCLIError.invalidValue(
                option: "--actor",
                value: actor
            )
        }
        do {
            let workspaceStore = try XcircuiteWorkspaceStore(
                projectRoot: projectRoot
            )
            guard let candidatePlanBinding = try await candidatePlanBinding(
                artifactID: candidatePlanArtifactID,
                path: candidatePlanPath,
                runID: runID,
                store: workspaceStore
            ) else {
                throw XcircuiteFlowCLIError.invalidValue(
                    option: "--candidate-plan-artifact-id/--candidate-plan-path",
                    value: "no exact candidate plan binding"
                )
            }
            let candidatePlan = try await workspaceStore.readJSON(
                XcircuiteCandidatePlan.self,
                from: candidatePlanBinding
            )
            guard candidatePlan.runID == runID else {
                throw XcircuiteFlowCLIError.invalidValue(
                    option: "--run-id",
                    value: runID
                )
            }
            let runtimeSpec = try XcircuiteFlowRuntimeSpec.load(
                from: runtimeConfig
            )
            try runtimeSpec.validate(projectRoot: projectRoot)
            let operationRegistry = try runtimeSpec.makeOperationRegistry(
                mutationInputReader: workspaceStore
            )
            let targetFacets = operationRegistry.mutationRegistration(for: candidatePlan.operationKey)?.targetFacetIDs
                ?? operationRegistry.stageThenImportRegistration(for: candidatePlan.operationKey)?.targetFacetIDs ?? []
            let isPhysical = targetFacets.contains(where: { $0.rawValue == "physical.implementation" })
            let physicalIntent: XcircuitePhysicalCandidateRetentionIntent?
            let rawPhysicalIntent: Data?
            if isPhysical {
                guard let physicalRetentionIntentPath else {
                    throw XcircuiteFlowCLIError.missingOption("--physical-retention-intent")
                }
                let content = try readPhysicalRetentionIntent(at: physicalRetentionIntentPath,
                    maximumByteCount: candidatePlan.editScope.budget.maximumPayloadByteCount)
                let intent = try JSONDecoder().decode(XcircuitePhysicalCandidateRetentionIntent.self, from: content)
                guard intent.schemaVersion == XcircuitePhysicalCandidateRetentionIntent.currentSchemaVersion,
                      intent.targetMountID == candidatePlan.editScope.targetMountID,
                      intent.evidenceDigest == candidatePlanBinding.reference.digest else {
                    throw XcircuiteFlowCLIError.invalidValue(option: "--physical-retention-intent",
                        value: "Expected the exact mount and retained candidate-plan evidence digest.")
                }
                physicalIntent = intent; rawPhysicalIntent = content
            } else {
                guard physicalRetentionIntentPath == nil else {
                    throw XcircuiteFlowCLIError.invalidValue(option: "--physical-retention-intent",
                        value: "Retention intent is specific to physical implementation mutations.")
                }
                physicalIntent = nil; rawPhysicalIntent = nil
            }
            let manifest = try await workspaceStore.loadManifest()
            let session = try await databaseHost.openWorkspace(
                projectRoot: projectRoot,
                manifest: manifest
            )
            do {
                let database = try await session.handle(
                    for: candidatePlan.editScope.targetMountID
                )
                let executor = XcircuiteCandidatePlanExecutor(
                    operationRegistry: operationRegistry
                )
                let execution: XcircuiteCandidateMutationExecution
                switch operationRegistry.registration(
                    for: candidatePlan.operationKey
                )?.kind {
                case .stageThenImport:
                    guard let importSourceRunID else {
                        throw XcircuiteFlowCLIError.missingOption(
                            "--import-source-run-id"
                        )
                    }
                    let retainedStageResult = try await
                        XcircuiteRetainedImportStageResultResolver(
                            workspaceStore: workspaceStore
                        ).resolve(
                            runID: importSourceRunID,
                            stageID: candidatePlan.operationKey.operationID,
                            maximumReferencedArtifactByteCount: candidatePlan
                                .editScope.budget.maximumPayloadByteCount
                        )
                    execution = try await executor.execute(
                        candidatePlan,
                        importing: retainedStageResult,
                        using: database
                    )
                case .mutation, .stage, .none:
                    execution = try await executor.execute(
                        candidatePlan,
                        using: database
                    )
                }
                let executionActor = FlowRunActor(
                    kind: .cli,
                    identifier: actor
                )
                let artifacts = try await XcircuiteCandidateMutationExecutionStore(
                    workspaceStore: workspaceStore
                ).persist(
                    execution,
                    candidatePlanArtifact: candidatePlanBinding,
                    actor: executionActor
                )
                if let physicalIntent, let rawPhysicalIntent {
                    let retention = await XcircuitePhysicalCandidateRetentionHook().retain(
                        commit: execution.commitExecution, intent: physicalIntent,
                        retainedPlanArtifact: candidatePlanBinding.reference, using: database)
                    let retentionArtifacts = try await XcircuitePhysicalCandidateRetentionStore(
                        workspaceStore: workspaceStore).persist(retention, rawIntent: rawPhysicalIntent,
                            runID: runID, candidatePlanArtifact: candidatePlanBinding,
                            commitExecutionArtifact: artifacts.commitExecution, actor: executionActor)
                    try await requireCleanShutdown(session)
                    return try encode(XcircuiteFlowCLIPhysicalCandidateExecutionOutput(
                        actor: executionActor, execution: execution, artifacts: artifacts,
                        retention: retention, retentionArtifacts: retentionArtifacts), pretty: pretty)
                }
                try await requireCleanShutdown(session)
                return try encode(
                    XcircuiteFlowCLICandidateExecutionOutput(
                        actor: executionActor,
                        execution: execution,
                        artifacts: artifacts
                    ),
                    pretty: pretty
                )
            } catch {
                let termination = await session.shutdown()
                if case .cleanupFailed(let providerProfileIDs) = termination {
                    throw XcircuiteFlowCLIError.databaseExecutionAndCleanupFailed(
                        execution: String(describing: error),
                        providerProfileIDs: providerProfileIDs
                            .map(\.diagnosticDescription)
                            .sorted()
                    )
                }
                throw error
            }
        } catch let error as XcircuiteFlowCLIError {
            throw error
        } catch {
            throw XcircuiteFlowCLIError.databaseBoundCandidateExecutionFailed(
                String(describing: error)
            )
        }
    }

    private static func readPhysicalRetentionIntent(at url: URL, maximumByteCount: UInt64) throws -> Data {
        guard maximumByteCount < UInt64(Int.max) else {
            throw XcircuiteFlowCLIError.invalidValue(option: "--physical-retention-intent",
                value: "The candidate payload bound cannot be represented by this host.")
        }
        let file = try FileHandle(forReadingFrom: url)
        var bytes = Data()
        do {
            // A short read is not EOF. Stop after the bound plus one refusing sentinel.
            let readLimit = Int(maximumByteCount) + 1
            while bytes.count < readLimit {
                let part = try file.read(upToCount: readLimit - bytes.count) ?? Data()
                if part.isEmpty { break }
                bytes.append(part)
            }
        } catch {
            do { try file.close() }
            catch { throw XcircuiteFlowCLIError.databaseBoundCandidateExecutionFailed("Retention intent read and close failed.") }
            throw error
        }
        try file.close()
        guard UInt64(bytes.count) <= maximumByteCount else {
            throw XcircuiteFlowCLIError.invalidValue(option: "--physical-retention-intent",
                value: "Retention intent exceeds the exact candidate payload budget.")
        }
        return bytes
    }

    private static func requireCleanShutdown(
        _ session: XcircuiteWorkspaceSession
    ) async throws {
        switch await session.shutdown() {
        case .closed, .alreadyClosed:
            return
        case .cleanupFailed(let providerProfileIDs):
            throw XcircuiteFlowCLIError.databaseWorkspaceCleanupFailed(
                providerProfileIDs.map(\.diagnosticDescription).sorted()
            )
        }
    }

    private static func candidatePlanBinding(
        artifactID: String?,
        path: String?,
        runID: String,
        store: XcircuiteWorkspaceStore
    ) async throws -> FlowArtifactBinding? {
        guard artifactID != nil || path != nil else {
            return nil
        }
        let manifest = try await store.loadRunManifest(runID: runID)
        let matches = manifest.artifacts.filter { binding in
            let identifierMatches = artifactID.map {
                binding.logicalID == $0
            } ?? true
            let pathMatches = path.map { requestedPath in
                guard case .local(_, _, let relativePath) = binding.availability else {
                    return false
                }
                return relativePath.stringValue == requestedPath
            } ?? true
            return identifierMatches && pathMatches
        }
        guard matches.count == 1, let binding = matches.first else {
            throw XcircuiteFlowCLIError.invalidValue(
                option: "--candidate-plan-artifact-id/--candidate-plan-path",
                value: "expected one retained binding, found \(matches.count)"
            )
        }
        return binding
    }

    static func runNumericRepairLoop(
        arguments: [String],
        context: XcircuiteFlowCLIExecutionContext
    ) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var runID: String?
        var problemArtifactID: String?
        var problemPath: String?
        var sourceNetlistArtifactID: String?
        var sourceNetlistPath: String?
        var editContextRequestPath: URL?
        var runtimeConfig: URL?
        var candidateStrategy = "adaptive-bounded-refinement"
        var maxCandidates = 9
        var maxIterations = 5
        var maximumVerificationArtifactByteCount: UInt64 = 16 * 1_024 * 1_024
        var actor = "xcircuite-numeric-repair-loop"
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--run-id":
                runID = try parser.requiredValue(after: argument)
            case "--problem-artifact-id":
                problemArtifactID = try parser.requiredValue(after: argument)
            case "--problem-path":
                problemPath = try parser.requiredValue(after: argument)
            case "--source-netlist-artifact-id":
                sourceNetlistArtifactID = try parser.requiredValue(after: argument)
            case "--source-netlist-path":
                sourceNetlistPath = try parser.requiredValue(after: argument)
            case "--edit-context-request":
                editContextRequestPath = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--runtime-config":
                runtimeConfig = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--candidate-strategy":
                candidateStrategy = try parser.requiredValue(after: argument)
            case "--max-candidates":
                maxCandidates = try parser.requiredInt(after: argument)
            case "--max-iterations":
                maxIterations = try parser.requiredInt(after: argument)
            case "--max-verification-artifact-bytes":
                maximumVerificationArtifactByteCount = try parser.requiredUInt64(
                    after: argument
                )
            case "--actor":
                actor = try parser.requiredValue(after: argument)
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return runNumericRepairLoopHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let runID else {
            throw XcircuiteFlowCLIError.missingOption("--run-id")
        }
        guard let databaseHost = context.databaseHost else {
            throw XcircuiteFlowCLIError.databaseBoundCandidateExecutionUnavailable
        }
        guard let editContextRequestPath else {
            throw XcircuiteFlowCLIError.missingOption("--edit-context-request")
        }
        guard let runtimeConfig else {
            throw XcircuiteFlowCLIError.missingOption("--runtime-config")
        }
        guard sourceNetlistArtifactID != nil || sourceNetlistPath != nil else {
            throw XcircuiteFlowCLIError.missingOption(
                "--source-netlist-artifact-id or --source-netlist-path"
            )
        }
        guard !actor.isEmpty else {
            throw XcircuiteFlowCLIError.invalidValue(
                option: "--actor",
                value: actor
            )
        }

        do {
            let workspaceStore = try XcircuiteWorkspaceStore(
                projectRoot: projectRoot
            )
            let problemBinding = try await numericRepairArtifactBinding(
                artifactID: problemArtifactID
                    ?? XcircuitePlanningArtifactStore.problemArtifactID,
                path: problemPath,
                runID: runID,
                expectedFormat: .json,
                store: workspaceStore
            )
            let planningProblem = try await workspaceStore.readJSON(
                XcircuiteCircuitPlanningProblem.self,
                from: problemBinding
            )
            guard planningProblem.runID == runID else {
                throw XcircuiteFlowCLIError.invalidValue(
                    option: "--run-id",
                    value: runID
                )
            }
            let sourceNetlist = try await numericRepairArtifactBinding(
                artifactID: sourceNetlistArtifactID,
                path: sourceNetlistPath,
                runID: runID,
                expectedFormat: .spice,
                store: workspaceStore
            )
            let editRequest = try decodeJSONFile(
                XcircuiteFlowCLIDatabaseEditContextRequest.self,
                from: editContextRequestPath,
                option: "--edit-context-request"
            )
            let runtimeSpec = try XcircuiteFlowRuntimeSpec.load(
                from: runtimeConfig
            )
            try runtimeSpec.validate(projectRoot: projectRoot)
            let manifest = try await workspaceStore.loadManifest()
            let workspaceID = try FlowWorkspaceID(
                rawValue: manifest.identity.projectID
            )
            let session = try await databaseHost.openWorkspace(
                projectRoot: projectRoot,
                manifest: manifest
            )
            do {
                let resolved = try await session.resolveEditContext(
                    targetMountID: editRequest.targetMountID,
                    baseRevision: editRequest.baseRevision,
                    operationID: editRequest.operationID,
                    editBudget: editRequest.editBudget,
                    resolutionBudget: editRequest.resolutionBudget,
                    resolvedAt: Date(
                        timeIntervalSince1970: editRequest.resolvedAt
                            .secondsSinceUnixEpoch
                    )
                )
                let database = try await session.handle(
                    for: editRequest.targetMountID
                )
                let result = try await XcircuiteDatabaseNumericRepairLoopRunner(
                    workspaceStore: workspaceStore,
                    artifactStore: XcircuitePlanningArtifactStore(
                        workspaceStore: workspaceStore
                    )
                ).run(
                    XcircuiteDatabaseNumericRepairLoopRequest(
                        planningProblem: planningProblem,
                        sourceNetlistArtifact: sourceNetlist,
                        editScope: resolved.editScope,
                        runtimeSpec: runtimeSpec,
                        workspaceID: workspaceID,
                        actor: FlowRunActor(
                            kind: .cli,
                            identifier: actor
                        ),
                        candidateStrategy: candidateStrategy,
                        maximumCandidateCount: maxCandidates,
                        maximumIterationCount: maxIterations,
                        maximumVerificationArtifactByteCount:
                            maximumVerificationArtifactByteCount
                    ),
                    using: database
                )
                try await requireCleanShutdown(session)
                return try encode(
                    XcircuiteFlowCLIDatabaseNumericRepairLoopOutput(
                        result: result
                    ),
                    pretty: pretty
                )
            } catch {
                let termination = await session.shutdown()
                if case .cleanupFailed(let providerProfileIDs) = termination {
                    throw XcircuiteFlowCLIError.databaseExecutionAndCleanupFailed(
                        execution: String(describing: error),
                        providerProfileIDs: providerProfileIDs
                            .map(\.diagnosticDescription)
                            .sorted()
                    )
                }
                throw error
            }
        } catch let error as XcircuiteFlowCLIError {
            throw error
        } catch {
            throw XcircuiteFlowCLIError.databaseBoundCandidateExecutionFailed(
                String(describing: error)
            )
        }
    }

    private static func numericRepairArtifactBinding(
        artifactID: String?,
        path: String?,
        runID: String,
        expectedFormat: ArtifactFormat,
        store: XcircuiteWorkspaceStore
    ) async throws -> FlowArtifactBinding {
        let ledger = try await store.loadRunLedger(runID: runID)
        let retained = Set(
            ledger.runManifest.artifacts
                + ledger.artifacts
                + (ledger.plan?.stageInputs.flatMap(\.artifacts) ?? [])
                + ledger.stages.flatMap(\.artifacts)
        )
        let matches = retained.filter { binding in
            let identifierMatches = artifactID.map {
                binding.logicalID == $0
            } ?? true
            let pathMatches = path.map { binding.path == $0 } ?? true
            return identifierMatches
                && pathMatches
                && binding.format == expectedFormat
        }
        guard matches.count == 1, let binding = matches.first else {
            throw XcircuiteFlowCLIError.invalidValue(
                option: "artifact selector",
                value: "expected one retained \(expectedFormat.rawValue) binding, found \(matches.count)"
            )
        }
        let integrity = await store.verifyArtifact(binding)
        guard integrity.isVerified else {
            throw XcircuiteFlowCLIError.readFailed(
                "Artifact \(binding.logicalID) failed exact content verification."
            )
        }
        return binding
    }

    static func generateImprovementArtifacts(arguments: [String]) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var runID: String?
        var problemArtifactID: String?
        var problemPath: String?
        var numericRepairLoopArtifactID: String?
        var numericRepairLoopPath: String?
        var generatedAt: String?
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--run-id":
                runID = try parser.requiredValue(after: argument)
            case "--problem-artifact-id":
                problemArtifactID = try parser.requiredValue(after: argument)
            case "--problem-path":
                problemPath = try parser.requiredValue(after: argument)
            case "--numeric-repair-loop-artifact-id":
                numericRepairLoopArtifactID = try parser.requiredValue(after: argument)
            case "--numeric-repair-loop-path":
                numericRepairLoopPath = try parser.requiredValue(after: argument)
            case "--generated-at":
                generatedAt = try parser.requiredValue(after: argument)
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return generateImprovementArtifactsHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let runID else {
            throw XcircuiteFlowCLIError.missingOption("--run-id")
        }

        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        let result = try await XcircuiteImprovementPlanningArtifactGenerator(
            workspaceStore: workspaceStore,
            artifactStore: XcircuitePlanningArtifactStore(workspaceStore: workspaceStore)
        ).generateImprovementPlanningArtifacts(
            request: XcircuiteImprovementPlanningArtifactGenerationRequest(
                runID: runID,
                problemArtifactID: problemArtifactID,
                problemPath: problemPath,
                numericRepairLoopArtifactID: numericRepairLoopArtifactID,
                numericRepairLoopPath: numericRepairLoopPath,
                generatedAt: generatedAt
            ),
            projectRoot: projectRoot
        )
        return try encode(result, pretty: pretty)
    }

    static func generatePlanningProblem(arguments: [String]) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var runID: String?
        var runtimeConfig: URL?
        var source: XcircuitePlanningProblemSource?
        var summaryArtifactID: String?
        var summaryPath: String?
        var layoutArtifactID: String?
        var layoutPath: String?
        var layoutNetlistPath: String?
        var schematicNetlistPath: String?
        var sourceNetlistPath: String?
        var technologyArtifactID: String?
        var technologyPath: String?
        var metricReportPath: String?
        var repairHintArtifactID: String?
        var repairHintPath: String?
        var actionDomainArtifactID: String?
        var actionDomainPath: String?
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--run-id":
                runID = try parser.requiredValue(after: argument)
            case "--runtime-config":
                runtimeConfig = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--source":
                source = try parsePlanningProblemSource(try parser.requiredValue(after: argument))
            case "--summary-artifact-id":
                summaryArtifactID = try parser.requiredValue(after: argument)
            case "--summary-path":
                summaryPath = try parser.requiredValue(after: argument)
            case "--layout-artifact-id":
                layoutArtifactID = try parser.requiredValue(after: argument)
            case "--layout-path":
                layoutPath = try parser.requiredValue(after: argument)
            case "--layout-netlist-path":
                layoutNetlistPath = try parser.requiredValue(after: argument)
            case "--schematic-netlist-path":
                schematicNetlistPath = try parser.requiredValue(after: argument)
            case "--source-netlist-path":
                sourceNetlistPath = try parser.requiredValue(after: argument)
            case "--technology-artifact-id":
                technologyArtifactID = try parser.requiredValue(after: argument)
            case "--technology-path":
                technologyPath = try parser.requiredValue(after: argument)
            case "--metric-report-path":
                metricReportPath = try parser.requiredValue(after: argument)
            case "--repair-hint-artifact-id":
                repairHintArtifactID = try parser.requiredValue(after: argument)
            case "--repair-hint-path":
                repairHintPath = try parser.requiredValue(after: argument)
            case "--action-domain-artifact-id":
                actionDomainArtifactID = try parser.requiredValue(after: argument)
            case "--action-domain-path":
                actionDomainPath = try parser.requiredValue(after: argument)
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return generatePlanningProblemHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let runID else {
            throw XcircuiteFlowCLIError.missingOption("--run-id")
        }
        guard let source else {
            throw XcircuiteFlowCLIError.missingOption("--source")
        }

        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        let operationRegistry: XcircuiteOperationRegistry
        if let runtimeConfig {
            let runtimeSpec = try decodeJSONFile(
                XcircuiteFlowRuntimeSpec.self,
                from: runtimeConfig,
                option: "--runtime-config"
            )
            try runtimeSpec.validate(projectRoot: projectRoot)
            operationRegistry = try runtimeSpec.makeOperationRegistry(
                mutationInputReader: workspaceStore
            )
        } else {
            operationRegistry = .empty
        }
        let result = try await XcircuitePlanningProblemGenerator(
            workspaceStore: workspaceStore,
            artifactStore: XcircuitePlanningArtifactStore(workspaceStore: workspaceStore),
            operationRegistry: operationRegistry
        ).generateRepairProblem(
            request: XcircuitePlanningProblemGenerationRequest(
                runID: runID,
                source: source,
                summaryArtifactID: summaryArtifactID,
                summaryPath: summaryPath,
                layoutArtifactID: layoutArtifactID,
                layoutPath: layoutPath,
                layoutNetlistPath: layoutNetlistPath,
                schematicNetlistPath: schematicNetlistPath,
                sourceNetlistPath: sourceNetlistPath,
                technologyArtifactID: technologyArtifactID,
                technologyPath: technologyPath,
                metricReportPath: metricReportPath,
                repairHintArtifactID: repairHintArtifactID,
                repairHintPath: repairHintPath,
                actionDomainArtifactID: actionDomainArtifactID,
                actionDomainPath: actionDomainPath
            ),
            projectRoot: projectRoot
        )
        return try encode(result, pretty: pretty)
    }

    static func parsePlanningProblemSource(_ value: String) throws -> XcircuitePlanningProblemSource {
        switch value {
        case "drc", "drc-summary":
            return .drcSummary
        case "lvs", "lvs-summary":
            return .lvsSummary
        case "pex", "pex-summary":
            return .pexSummary
        case "intent", "initial-design-intent":
            return .initialDesignIntent
        case "simulation", "simulation-diagnostic":
            return .simulationDiagnostic
        case "logic", "logic-diagnostic":
            return .logicDiagnostic
        case "rtl", "rtl-diagnostic":
            return .rtlDiagnostic
        case "dft", "dft-diagnostic":
            return .dftDiagnostic
        case "physical", "physical-diagnostic":
            return .physicalDiagnostic
        case "timing", "timing-diagnostic":
            return .timingDiagnostic
        case "electrical", "electrical-diagnostic":
            return .electricalDiagnostic
        case "release", "release-diagnostic":
            return .releaseDiagnostic
        default:
            throw XcircuitePlanningProblemGenerationError.unsupportedSource(value)
        }
    }

}
