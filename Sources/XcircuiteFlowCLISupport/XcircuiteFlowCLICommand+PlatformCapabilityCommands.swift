import Foundation
import DesignFlowKernel
import Xcircuite

extension XcircuiteFlowCLICommand {
    static func inspectPlatformCapabilities(arguments: [String]) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var runID = "capability-inspection"
        var generatedAt = "1970-01-01T00:00:00Z"
        var testEvidenceURL: URL?
        var evidenceRoot: URL?
        var outputURL: URL?
        var projectRoot: URL?
        var runtimeConfig: URL?
        var behavioralEvidenceBindingURLs: [URL] = []
        var productionQualificationRequestURLs: [URL] = []
        var lineageBindingURLs: [URL] = []
        var executeTests = false
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--run-id":
                runID = try parser.requiredValue(after: argument)
            case "--generated-at":
                generatedAt = try parser.requiredValue(after: argument)
            case "--test-evidence":
                testEvidenceURL = URL(fileURLWithPath: try parser.requiredValue(after: argument))
            case "--evidence-root":
                evidenceRoot = URL(
                    fileURLWithPath: try parser.requiredValue(after: argument),
                    isDirectory: true
                ).standardizedFileURL
            case "--out":
                outputURL = URL(filePath: try parser.requiredValue(after: argument))
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--runtime-config":
                runtimeConfig = URL(filePath: try parser.requiredValue(after: argument))
            case "--behavioral-evidence-binding":
                behavioralEvidenceBindingURLs.append(
                    URL(filePath: try parser.requiredValue(after: argument))
                )
            case "--production-qualification-request":
                productionQualificationRequestURLs.append(
                    URL(filePath: try parser.requiredValue(after: argument))
                )
            case "--lineage-binding":
                lineageBindingURLs.append(
                    URL(filePath: try parser.requiredValue(after: argument))
                )
            case "--execute-tests":
                executeTests = true
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return inspectPlatformCapabilitiesHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        let registryContext = try await makeReadinessRegistryContext(
            projectRoot: projectRoot,
            runtimeConfig: runtimeConfig,
            behavioralEvidenceBindingURLs: behavioralEvidenceBindingURLs,
            productionQualificationRequestURLs: productionQualificationRequestURLs
        )
        let snapshot = try XcircuiteToolCapabilityDeclarationBuilder(
            operationRegistry: registryContext.operationRegistry
        ).snapshot(
            runID: runID,
            generatedAt: generatedAt
        )
        var testEvidence = try testEvidenceURL.map { try loadPlatformCapabilityTestEvidence(from: $0) }
        var verifications: [XcircuitePlatformCapabilityTestEvidenceVerification] = []
        if executeTests {
            guard let evidenceRoot else {
                throw XcircuiteFlowCLIError.missingOption("--evidence-root")
            }
            guard let declarations = testEvidence else {
                throw XcircuiteFlowCLIError.missingOption("--test-evidence")
            }
            var executedEvidence: [XcircuitePlatformCapabilityTestEvidence] = []
            let runner = XcircuitePlatformCapabilityTestRunner()
            for declaration in declarations {
                let run = try await runner.run(
                    declaration: declaration,
                    evidenceRoot: evidenceRoot
                )
                executedEvidence.append(run.evidence)
                verifications.append(run.verification)
            }
            testEvidence = executedEvidence
        }
        let lineageVerifications = try await auditAgentLoopLineages(
            bindingURLs: lineageBindingURLs,
            registryContext: registryContext
        )
        let report = XcircuitePlatformCapabilityReadinessAssessor().assess(
            actionDomainSnapshot: snapshot,
            testEvidence: testEvidence,
            evidenceRoot: evidenceRoot,
            verifications: verifications,
            agentLoopLineageVerifications: lineageVerifications
        )
        if let outputURL {
            try write(report, to: outputURL, pretty: pretty)
        }
        return try encode(report, pretty: pretty)
    }

    private static func makeReadinessRegistryContext(
        projectRoot: URL?,
        runtimeConfig: URL?,
        behavioralEvidenceBindingURLs: [URL],
        productionQualificationRequestURLs: [URL]
    ) async throws -> ReadinessRegistryContext {
        let requiresRuntime = !behavioralEvidenceBindingURLs.isEmpty
            || !productionQualificationRequestURLs.isEmpty
        guard let runtimeConfig else {
            if requiresRuntime {
                throw XcircuiteFlowCLIError.missingOption("--runtime-config")
            }
            return ReadinessRegistryContext(
                operationRegistry: .empty,
                workspaceStore: nil
            )
        }
        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }

        let runtimeSpec = try decodeJSONFile(
            XcircuiteFlowRuntimeSpec.self,
            from: runtimeConfig,
            option: "--runtime-config"
        )
        try runtimeSpec.validate(projectRoot: projectRoot)
        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        let baseRegistry = try runtimeSpec.makeOperationRegistry(
            mutationInputReader: workspaceStore
        )
        let verifier = XcircuiteOperationReadinessEvidenceVerifier(
            reader: workspaceStore
        )
        var behavioralEvidence: [XcircuiteVerifiedOperationBehavioralEvidence] = []
        for url in behavioralEvidenceBindingURLs {
            for binding in try decodeList(
                FlowArtifactBinding.self,
                from: url,
                option: "--behavioral-evidence-binding"
            ) {
                let evidence = try await workspaceStore.readJSON(
                    XcircuiteOperationBehavioralEvidence.self,
                    from: binding
                )
                guard let registration = baseRegistry.registration(
                    for: evidence.operationKey
                ) else {
                    throw XcircuiteFlowCLIError.readFailed(
                        "Behavioral evidence references an unregistered operation: \(evidence.operationKey.domainID)/\(evidence.operationKey.operationID)."
                    )
                }
                behavioralEvidence.append(
                    try await verifier.verifyBehavioralEvidence(
                        binding,
                        for: registration,
                        maximumArtifactByteCount: 64 * 1_024 * 1_024
                    )
                )
            }
        }
        let behavioralRegistry = try runtimeSpec.makeOperationRegistry(
            mutationInputReader: workspaceStore,
            behavioralEvidence: behavioralEvidence
        )
        let behavioralByKey = Dictionary(
            uniqueKeysWithValues: behavioralEvidence.map {
                ($0.operationKey, $0)
            }
        )
        var productionQualifications: [XcircuiteVerifiedOperationProductionQualification] = []
        for url in productionQualificationRequestURLs {
            for request in try decodeList(
                XcircuiteOperationProductionQualificationRequest.self,
                from: url,
                option: "--production-qualification-request"
            ) {
                guard let registration = behavioralRegistry.registration(
                    for: request.operationKey
                ) else {
                    throw XcircuiteFlowCLIError.readFailed(
                        "Production qualification references an unregistered operation: \(request.operationKey.domainID)/\(request.operationKey.operationID)."
                    )
                }
                guard let behavior = behavioralByKey[request.operationKey] else {
                    throw XcircuiteFlowCLIError.readFailed(
                        "Production qualification requires verified behavioral evidence for \(request.operationKey.domainID)/\(request.operationKey.operationID)."
                    )
                }
                productionQualifications.append(
                    try await verifier.verifyProductionQualification(
                        recordArtifact: request.recordArtifact,
                        supportingArtifacts: request.supportingArtifacts,
                        expectedToolID: request.expectedToolID,
                        for: registration,
                        behavioralEvidence: behavior,
                        evaluatedAt: request.evaluatedAt,
                        maximumArtifactByteCount: 64 * 1_024 * 1_024
                    )
                )
            }
        }
        return ReadinessRegistryContext(
            operationRegistry: try runtimeSpec.makeOperationRegistry(
                mutationInputReader: workspaceStore,
                behavioralEvidence: behavioralEvidence,
                productionQualifications: productionQualifications
            ),
            workspaceStore: workspaceStore
        )
    }

    private static func auditAgentLoopLineages(
        bindingURLs: [URL],
        registryContext: ReadinessRegistryContext
    ) async throws -> [XcircuiteAgentLoopLineageVerification] {
        guard !bindingURLs.isEmpty else { return [] }
        guard let workspaceStore = registryContext.workspaceStore else {
            throw XcircuiteFlowCLIError.missingOption("--runtime-config")
        }
        let auditor = XcircuiteAgentLoopLineageAuditor(
            operationRegistry: registryContext.operationRegistry,
            reader: workspaceStore
        )
        var verifications: [XcircuiteAgentLoopLineageVerification] = []
        for url in bindingURLs {
            for binding in try decodeList(
                FlowArtifactBinding.self,
                from: url,
                option: "--lineage-binding"
            ) {
                verifications.append(
                    try await auditor.audit(lineageArtifact: binding)
                )
            }
        }
        return verifications
    }

    private static func decodeList<Value: Decodable>(
        _ type: Value.Type,
        from url: URL,
        option: String
    ) throws -> [Value] {
        let data = try readInputFileData(from: url, option: option)
        let decoder = JSONDecoder()
        do {
            return try decoder.decode([Value].self, from: data)
        } catch {
            // The input contract also permits one typed value per file.
        }
        do {
            return [try decoder.decode(Value.self, from: data)]
        } catch {
            throw XcircuiteFlowCLIError.readFailed(
                "Invalid JSON for \(option) at \(url.path(percentEncoded: false)): \(String(describing: error))"
            )
        }
    }

    private static func loadPlatformCapabilityTestEvidence(
        from url: URL
    ) throws -> [XcircuitePlatformCapabilityTestEvidence] {
        let data = try readInputFileData(from: url, option: "--test-evidence")
        let decoder = JSONDecoder()
        do {
            let evidence = try decoder.decode([XcircuitePlatformCapabilityTestEvidence].self, from: data)
            return evidence
        } catch {
            do {
                let report = try decoder.decode(XcircuitePlatformCapabilityReadinessReport.self, from: data)
                return report.testEvidence
            } catch {
                throw XcircuiteFlowCLIError.readFailed(
                    "Invalid JSON for --test-evidence at \(url.path(percentEncoded: false)): expected a test evidence array or platform capability readiness report."
                )
            }
        }
    }
}

private struct ReadinessRegistryContext {
    let operationRegistry: XcircuiteOperationRegistry
    let workspaceStore: XcircuiteWorkspaceStore?
}
