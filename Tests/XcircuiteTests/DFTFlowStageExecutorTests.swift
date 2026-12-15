import CircuiteFoundation
import DesignFlowKernel
import DFTCore
import Foundation
import LogicIR
import LogicDesignSerialization
import PDKCore
import Testing
import TimingCore
import ToolQualification
@testable import Xcircuite

private enum DFTFlowStageExecutorTestError: Error {
    case expectedLocalAvailability(String)
    case availabilityIdentityMismatch(String)
    case unexpectedArtifactRoot(String)
}

@Suite("DFT flow stage executors")
struct DFTFlowStageExecutorTests {
    @Test("scan insertion executes through the canonical flow context")
    func executesScanStage() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let runID = "dft-scan-run"
        let sourceSnapshot = try LogicDesignSnapshotCodec.finalized(makeGateSnapshot())
        let designData = try LogicDesignSnapshotCodec.encode(sourceSnapshot)
        let designArtifact = try writeArtifact(
            root: root,
            path: "design.json",
            artifactID: "design",
            data: designData,
            kind: .netlist,
            role: .input
        )
        let pdkArtifact = try writeArtifact(
            root: root,
            path: "pdk.json",
            artifactID: "pdk",
            data: Data(Self.pdkManifest.utf8),
            kind: .technology,
            role: .input
        )
        let libraryManifest = makeCellLibraryManifest(
            pdkDigest: pdkArtifact.reference.digest.hexadecimalValue
        )
        let libraryData = try DFTCellLibraryManifestCodec.encode(libraryManifest)
        let libraryArtifact = try writeArtifact(
            root: root,
            path: "cell-library.json",
            artifactID: "cell-library",
            data: libraryData,
            kind: .technology,
            role: .input
        )
        let timingArtifact = try writeArtifact(
            root: root,
            path: "cell-timing.lib",
            artifactID: "cell-timing",
            data: Data(Self.cellTimingLibrary.utf8),
            kind: .technology,
            format: .liberty,
            role: .input
        )
        let request = try makeRequest(
            root: root,
            runID: runID,
            designArtifact: designArtifact,
            designDigest: try LogicDesignSnapshotCodec.digest(sourceSnapshot),
            cellLibraryReference: DFTCellLibraryReference(
                artifact: libraryArtifact.reference,
                processID: libraryManifest.processID,
                version: libraryManifest.version,
                manifestDigest: try DFTCellLibraryManifestCodec.digest(libraryManifest),
                timingLibraryArtifact: timingArtifact.reference
            ),
            additionalInputBindings: [libraryArtifact, timingArtifact],
            pdkArtifact: pdkArtifact
        )
        try DFTArtifactJSONEncoder().encode(request).write(
            to: root.appending(path: "dft-request.json"),
            options: .atomic
        )

        let result = try await DFTFlowStageExecutor(
            stageID: "dft.scan",
            requestInput: .path("dft-request.json"),
            expectedOperation: .scanInsertion
        ).execute(
            stage: FlowStageDefinition(stageID: "dft.scan", displayName: "DFT scan insertion"),
            context: try await makeContext(root: root, runID: runID)
        )
        #expect(result.status == .succeeded, "\(result.diagnostics)")
        #expect(result.gates.contains { $0.gateID == "dft" && $0.status == .passed })
        #expect(Set(result.artifacts.map(\.logicalID)) == [
            "design",
            "constraints",
            "pdk",
            "cell-library",
            "cell-timing",
            "dft-request",
            "dft-transformed-design",
            "dft-scan-implementation",
            "dft-design-diff",
            "dft-result",
        ])
        let transformed = try #require(
            result.artifacts.first {
                $0.logicalID == "dft-transformed-design"
            }
        )
        let transformedURL = try localArtifactURL(for: transformed, root: root)
        #expect(
            FileManager.default.fileExists(
                atPath: transformedURL.path(percentEncoded: false)
            )
        )
    }

    @Test("scan evidence feeds exact ATPG through the canonical flow context")
    func executesRealizedScanATPGStage() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let runID = "dft-realized-scan-atpg-run"
        let sourceSnapshot = try LogicDesignSnapshotCodec.finalized(
            makeGateSnapshot()
        )
        let sourceArtifact = try writeArtifact(
            root: root,
            path: "design.json",
            artifactID: "design",
            data: try LogicDesignSnapshotCodec.encode(sourceSnapshot),
            kind: .netlist,
            role: .input
        )
        let pdkArtifact = try writeArtifact(
            root: root,
            path: "pdk.json",
            artifactID: "pdk",
            data: Data(Self.pdkManifest.utf8),
            kind: .technology,
            role: .input
        )
        let library = makeCellLibraryManifest(
            pdkDigest: pdkArtifact.reference.digest.hexadecimalValue
        )
        let libraryArtifact = try writeArtifact(
            root: root,
            path: "cell-library.json",
            artifactID: "cell-library",
            data: try DFTCellLibraryManifestCodec.encode(library),
            kind: .technology,
            role: .input
        )
        let timingArtifact = try writeArtifact(
            root: root,
            path: "cell-timing.lib",
            artifactID: "cell-timing",
            data: Data(Self.cellTimingLibrary.utf8),
            kind: .technology,
            format: .liberty,
            role: .input
        )
        let libraryReference = DFTCellLibraryReference(
            artifact: libraryArtifact.reference,
            processID: library.processID,
            version: library.version,
            manifestDigest: try DFTCellLibraryManifestCodec.digest(library),
            timingLibraryArtifact: timingArtifact.reference
        )
        let scanRequest = try makeRequest(
            root: root,
            runID: runID,
            designArtifact: sourceArtifact,
            designDigest: try LogicDesignSnapshotCodec.digest(sourceSnapshot),
            cellLibraryReference: libraryReference,
            additionalInputBindings: [libraryArtifact, timingArtifact],
            pdkArtifact: pdkArtifact
        )
        try DFTArtifactJSONEncoder().encode(scanRequest).write(
            to: root.appending(path: "dft-scan-request.json"),
            options: .atomic
        )
        let context = try await makeContext(root: root, runID: runID)
        let scanStage = try await DFTFlowStageExecutor(
            stageID: "dft.scan",
            requestInput: .path("dft-scan-request.json"),
            expectedOperation: .scanInsertion
        ).execute(
            stage: FlowStageDefinition(
                stageID: "dft.scan",
                displayName: "DFT scan insertion"
            ),
            context: context
        )
        #expect(scanStage.status == .succeeded, "\(scanStage.diagnostics)")
        let transformedArtifact = try #require(
            scanStage.artifacts.first {
                $0.logicalID == "dft-transformed-design"
            }
        )
        let implementationArtifact = try #require(
            scanStage.artifacts.first {
                $0.logicalID == "dft-scan-implementation"
            }
        )
        let transformedSnapshot = try LogicDesignSnapshotCodec.decode(
            Data(contentsOf: try localArtifactURL(for: transformedArtifact, root: root))
        )
        let transformedDigest = try #require(
            transformedSnapshot.designDigest
        )
        let transformedInput = try dftBinding(from: transformedArtifact)
        let implementationInput = try dftBinding(from: implementationArtifact)
        let atpgRequest = DFTRequest(
            runID: runID,
            inputBindings: scanRequest.inputBindings + [
                transformedInput,
                implementationInput,
            ],
            design: LogicDesignReference(
                artifact: transformedArtifact.reference,
                topDesignName: "top",
                designDigest: transformedDigest
            ),
            constraints: scanRequest.constraints,
            pdk: scanRequest.pdk,
            cellLibrary: libraryReference,
            scanImplementation: DFTScanImplementationReference(
                artifact: implementationArtifact.reference,
                transformedDesignDigest: transformedDigest
            ),
            operation: .atpg,
            scanArchitecture: scanRequest.scanArchitecture,
            atpgConfiguration: DFTATPGConfiguration(
                patternLength: 16,
                faultSource: .gateLevel,
                maximumExhaustiveInputCount: 8
            )
        )
        try DFTArtifactJSONEncoder().encode(atpgRequest).write(
            to: root.appending(path: "dft-atpg-request.json"),
            options: .atomic
        )

        let atpgStage = try await DFTFlowStageExecutor(
            stageID: "dft.atpg",
            requestInput: .path("dft-atpg-request.json"),
            expectedOperation: .atpg
        ).execute(
            stage: FlowStageDefinition(
                stageID: "dft.atpg",
                displayName: "DFT ATPG"
            ),
            context: context
        )

        #expect(atpgStage.status == .succeeded, "ATPG diagnostics: \(atpgStage.diagnostics)")
        #expect(atpgStage.gates.contains {
            $0.gateID == "dft" && $0.status == .passed
        })
        #expect(atpgStage.artifacts.contains {
            $0.logicalID == "dft-scan-pattern-execution-plan"
                && $0.kind == .testPattern
                && $0.format == .json
        })
        let resultArtifact = try #require(
            atpgStage.artifacts.first { $0.logicalID == "dft-result" }
        )
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let retainedResult = try decoder.decode(
            DFTResult.self,
            from: Data(
                contentsOf: try localArtifactURL(for: resultArtifact, root: root)
            )
        )
        #expect(retainedResult.status == .completed)
        #expect(
            retainedResult.payload.scanPatternExecutionPlan?.patterns.isEmpty
                == false
        )
    }

    @Test("DFT flow stage rejects a request for another operation")
    func rejectsOperationMismatch() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let runID = "dft-operation-mismatch"
        let sourceSnapshot = try LogicDesignSnapshotCodec.finalized(makeGateSnapshot())
        let designArtifact = try writeArtifact(
            root: root,
            path: "design.json",
            artifactID: "design",
            data: try LogicDesignSnapshotCodec.encode(sourceSnapshot),
            kind: .netlist,
            role: .input
        )
        let request = try makeRequest(
            root: root,
            runID: runID,
            designArtifact: designArtifact,
            designDigest: try LogicDesignSnapshotCodec.digest(sourceSnapshot)
        )
        try DFTArtifactJSONEncoder().encode(request).write(
            to: root.appending(path: "dft-request.json"),
            options: .atomic
        )

        let result = try await DFTFlowStageExecutor(
            stageID: "dft.atpg",
            requestInput: .path("dft-request.json"),
            expectedOperation: .atpg
        ).execute(
            stage: FlowStageDefinition(stageID: "dft.atpg", displayName: "DFT ATPG"),
            context: try await makeContext(root: root, runID: runID)
        )

        #expect(result.status == .blocked)
        #expect(result.diagnostics.contains { $0.code == "DFT_OPERATION_MISMATCH" })
    }

    @Test("DFT executor specs round-trip with current fields")
    func stageSpecsRoundTrip() async throws {
        let scan = XcircuiteFlowStageExecutorSpec.dftExecution(
            .init(
                stageID: "dft.scan",
                operation: .scanInsertion,
                requestPath: "dft-request.json"
            )
        )
        let correlation = XcircuiteFlowStageExecutorSpec.dftOracleCorrelation(
            .init(
                corpusInput: .path("dft-corpus.json"),
                observationsInput: .path("dft-observations.json")
            )
        )
        let processEvidence = XcircuiteFlowStageExecutorSpec.processQualificationEvidenceBuild(
            .init(buildRequestInput: .path("dft-process-evidence-request.json"))
        )

        for spec in [scan, correlation, processEvidence] {
            let decoded = try JSONDecoder().decode(
                XcircuiteFlowStageExecutorSpec.self,
                from: JSONEncoder().encode(spec)
            )
            #expect(decoded == spec)
        }

        let runtimeSpec = XcircuiteFlowRuntimeSpec(executors: [scan, correlation, processEvidence])
        #expect(runtimeSpec.schemaVersion == XcircuiteFlowRuntimeSpec.currentSchemaVersion)
        let obsoleteData = try JSONEncoder().encode(
            XcircuiteFlowRuntimeSpec(schemaVersion: 1, executors: [])
        )
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(XcircuiteFlowRuntimeSpec.self, from: obsoleteData)
        }
    }

    @Test("Process evidence requires explicit availability and succeeds with exact stage inputs")
    func executesCorrelationAndProcessEvidenceStages() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let runID = "dft-qualification-run"
        let now = Date()
        let processQualification = try makeProcessQualificationBuildRequest(
            root: root,
            processID: "fixture-process",
            toolID: "qualified-scan",
            implementationID: "qualified-scan",
            now: now
        )
        let buildRequest = processQualification.request
        try JSONEncoder().encode(buildRequest).write(
            to: root.appending(path: "dft-process-evidence-request.json"),
            options: .atomic
        )
        let requestDigest = String(repeating: "a", count: 64)
        let expectation = DFTOracleCaseExpectation(expectedStatus: .completed)
        let expectationData = try JSONEncoder().encode(expectation)
        let oracleArtifact = try writeArtifact(
            root: root,
            path: "oracle/expectation.json",
            artifactID: "oracle-case",
            data: expectationData,
            kind: .evidence,
            role: .input
        )
        let corpus = DFTOracleCorpus(
            corpusID: "fixture-corpus",
            revision: "fixture-revision",
            processID: "fixture-process",
            pdkDigest: buildRequest.scope.pdkDigest ?? "",
            cases: [
                DFTOracleCorpusCase(
                    caseID: "scan-case",
                    operation: .scanInsertion,
                    requestDigest: requestDigest,
                    expectation: expectation,
                    oracleArtifact: oracleArtifact
                ),
            ]
        )
        let observation = DFTOracleCaseObservation(
            caseID: "scan-case",
            operation: .scanInsertion,
            requestDigest: requestDigest,
            result: try DFTResult(
                schemaVersion: DFTRequest.currentSchemaVersion,
                runID: "native-case-run",
                status: .completed,
                provenance: try ExecutionProvenance(
                    producer: try ProducerIdentity(
                        kind: .engine,
                        identifier: "qualified-scan",
                        version: "1.0.0"
                    ),
                    startedAt: now.addingTimeInterval(-2),
                    completedAt: now.addingTimeInterval(-1)
                ),
                payload: DFTPayload(transformedDesign: nil, faultCoverage: nil)
            )
        )
        try JSONEncoder().encode(corpus).write(
            to: root.appending(path: "dft-corpus.json"),
            options: .atomic
        )
        try JSONEncoder().encode([observation]).write(
            to: root.appending(path: "dft-observations.json"),
            options: .atomic
        )

        let correlationResult = try await DFTOracleCorrelationFlowStageExecutor(
            corpusInput: .path("dft-corpus.json"),
            observationsInput: .path("dft-observations.json")
        ).execute(
            stage: FlowStageDefinition(
                stageID: "dft.oracle-correlation",
                displayName: "DFT oracle correlation"
            ),
            context: try await makeContext(root: root, runID: runID)
        )

        #expect(correlationResult.status == .succeeded)
        #expect(correlationResult.gates.contains {
            $0.gateID == "dft-oracle-correlation" && $0.status == .passed
        })
        #expect(correlationResult.artifacts.contains {
            $0.logicalID == "dft-evidence-provenance"
                && isExactLocalBinding($0)
        })
        #expect(correlationResult.artifacts.contains {
            $0.logicalID == "dft-process-qualification-evidence"
        } == false)

        let evidenceResult = try await ProcessQualificationEvidenceBuilderFlowStageExecutor(
            buildRequestInput: .path("dft-process-evidence-request.json")
        ).execute(
            stage: FlowStageDefinition(
                stageID: "tool-qualification.process-evidence-build",
                displayName: "Tool process qualification evidence"
            ),
            context: try await makeContext(root: root, runID: runID)
        )

        #expect(evidenceResult.status == .blocked)
        #expect(evidenceResult.gates.contains {
            $0.gateID == "tool-process-qualification-evidence" && $0.status == .blocked
        })
        #expect(evidenceResult.diagnostics.contains {
            $0.code == "TOOL_PROCESS_QUALIFICATION_EVIDENCE_INVALID"
                && $0.message.contains("availability")
        })
        #expect(evidenceResult.artifacts.isEmpty)

        let admittedContext = try await makeContext(root: root, runID: runID)
            .withStageInputArtifacts(processQualification.bindings)
        let admittedEvidenceResult = try await ProcessQualificationEvidenceBuilderFlowStageExecutor(
            buildRequestInput: .path("dft-process-evidence-request.json")
        ).execute(
            stage: FlowStageDefinition(
                stageID: "tool-qualification.process-evidence-build",
                displayName: "Tool process qualification evidence"
            ),
            context: admittedContext
        )

        #expect(admittedEvidenceResult.status == .succeeded)
        #expect(admittedEvidenceResult.gates.contains {
            $0.gateID == "tool-process-qualification-evidence" && $0.status == .passed
        })
        #expect(admittedEvidenceResult.artifacts.contains {
            $0.logicalID == "tool-process-qualification-evidence-build-request"
                && isExactLocalBinding($0)
        })
        #expect(admittedEvidenceResult.artifacts.contains {
            $0.logicalID == "tool-process-qualification-evidence"
                && $0.kind == .evidence
                && isExactLocalBinding($0)
        })
        let persisted = try #require(admittedEvidenceResult.artifacts.first {
            $0.logicalID == "tool-process-qualification-evidence"
        })
        let evidence = try JSONDecoder().decode(ToolProcessQualificationEvidence.self,
            from: await admittedContext.infrastructure.loadArtifactContent(for: persisted))
        let originals = processQualification.bindings.filter {
            $0.logicalID == "qualification-primary-original" || $0.logicalID == "qualification-oracle-original"
        }.map(\.reference)
        #expect(originals.count == 2)
        #expect(Set(originals).isSubset(of: Set(evidence.outputArtifacts)))
        #expect(evidence.qualifiedModelIDs.isEmpty)
    }

    @Test("host process evidence refuses unavailable and altered originals and exact source inputs",
        arguments: ["primary-original", "input", "assessment-policy", "metric-definition", "metric-criterion"], ["missing", "altered"])
    func refusesInvalidRetainedCaseArtifact(_ name: String, _ failure: String) async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let fixture = try makeProcessQualificationBuildRequest(root: root, processID: "fixture-process",
            toolID: "qualified-scan", implementationID: "qualified-scan", now: Date())
        try JSONEncoder().encode(fixture.request).write(
            to: root.appending(path: "dft-process-evidence-request.json"), options: .atomic)
        let original = try #require(fixture.bindings.first { $0.logicalID == "qualification-\(name)" })
        var bindings = fixture.bindings
        if failure == "missing" {
            bindings.removeAll { $0.reference == original.reference }
        } else {
            let url = root.appending(path: try original.requireLocalRelativePath().stringValue)
            var bytes = try Data(contentsOf: url)
            bytes[0] ^= 1
            #expect(UInt64(bytes.count) == original.reference.byteCount)
            try bytes.write(to: url, options: .atomic)
        }
        let context = try await makeContext(root: root, runID: "retained-original-refusal")
            .withStageInputArtifacts(bindings)
        let executor = ProcessQualificationEvidenceBuilderFlowStageExecutor(
            buildRequestInput: .path("dft-process-evidence-request.json"))
        let result = try await executor.execute(stage: .init(stageID: executor.stageID, displayName: "Qualification"),
            context: context)
        #expect(result.status == .blocked)
        #expect(result.artifacts.isEmpty)
        #expect(result.diagnostics.contains { $0.code == "TOOL_PROCESS_QUALIFICATION_EVIDENCE_INVALID" })
    }

    @Test("complete health identity does not qualify metrics without a pinned policy", .timeLimit(.minutes(1)))
    func completeIdentityStillRequiresAssessmentPolicy() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let fixture = try makeProcessQualificationBuildRequest(root: root, processID: "fixture-process",
            toolID: "qualified-scan", implementationID: "qualified-scan", now: Date())
        var request = fixture.request
        request.scope.assessmentPolicyArtifact = nil
        #expect(request.scope.isCompleteForProduction)
        try JSONEncoder().encode(request).write(to: root.appending(path: "missing-policy.json"), options: .atomic)
        let executor = ProcessQualificationEvidenceBuilderFlowStageExecutor(buildRequestInput: .path("missing-policy.json"))
        let context = try await makeContext(root: root, runID: "missing-assessment-policy")
            .withStageInputArtifacts(fixture.bindings)
        let result = try await executor.execute(stage: .init(stageID: executor.stageID, displayName: "Missing policy"), context: context)
        #expect(result.status == .blocked)
        #expect(result.artifacts.isEmpty)
    }

    private func makeProcessQualificationBuildRequest(
        root: URL,
        processID: String,
        toolID: String,
        implementationID: String,
        now: Date
    ) throws -> (
        request: ToolProcessQualificationEvidenceBuildRequest,
        bindings: [FlowArtifactBinding]
    ) {
        let toolProducer = try ProducerIdentity(
            kind: .tool,
            identifier: implementationID,
            version: "1.0.0"
        )
        let oracleProducer = try ProducerIdentity(
            kind: .tool,
            identifier: "independent-dft-oracle",
            version: "2.0.0"
        )
        let tool = try writeQualificationArtifact(
            root: root,
            name: "tool",
            producer: toolProducer
        )
        let processProfile = try writeQualificationArtifact(root: root, name: "process-profile")
        let pdk = try writeQualificationArtifact(root: root, name: "pdk")
        let ruleDeck = try writeQualificationArtifact(root: root, name: "rule-deck")
        let oracleTool = try writeQualificationArtifact(
            root: root,
            name: "oracle-tool",
            producer: oracleProducer
        )
        let identity = ToolProcessQualificationArtifacts(
            toolExecutable: tool.reference,
            processProfile: processProfile.reference,
            pdk: pdk.reference,
            ruleDeck: ruleDeck.reference,
            oracleExecutable: oracleTool.reference
        )
        var scope = ToolQualificationScope(
            implementationID: implementationID,
            toolVersion: "1.0.0",
            binaryDigest: tool.reference.digest.hexadecimalValue,
            algorithmVersion: "dft-v1",
            processProfileID: processID,
            processProfileDigest: processProfile.reference.digest.hexadecimalValue,
            deckDigest: ruleDeck.reference.digest.hexadecimalValue,
            pdkID: "fixture-pdk",
            pdkDigest: pdk.reference.digest.hexadecimalValue,
            oracle: ToolOracleQualificationScope(
                implementationID: "independent-dft-oracle",
                version: "2.0.0",
                binaryDigest: oracleTool.reference.digest.hexadecimalValue
            )
        )
        let input = try writeQualificationArtifact(root: root, name: "input")
        let output = try writeQualificationArtifact(root: root, name: "output")
        let oracleOutput = try writeQualificationArtifact(root: root, name: "oracle-output")
        let issuer = try ProducerIdentity(
            kind: .engine,
            identifier: "dft-qualification-runner",
            version: "1.0.0"
        )
        let checkedAt = now.addingTimeInterval(-30)
        // Fixed fixture policy is selected before the independent original outputs.
        let domain = try writeQualificationArtifact(root: root, name: "metric-domain")
        let requirement = try writeQualificationArtifact(root: root, name: "metric-requirement")
        let definition = try writeQualificationArtifact(root: root, name: "metric-definition",
            data: ToolQualificationMetricDefinition(metricID: "result", unitID: "fixture-scalar",
                extractionID: "fixture-complete", domainArtifact: domain.reference).canonicalData())
        let criterion = try writeQualificationArtifact(root: root, name: "metric-criterion",
            data: ToolQualificationMetricCriterion(purpose: .implementationCorrelation,
                metricDefinitionArtifact: definition.reference, requirementArtifact: requirement.reference,
                referenceValue: 1, comparisonRule: .absolute(maximumError: 0)).canonicalData())
        let agreement = try writeQualificationArtifact(root: root, name: "metric-agreement",
            data: ToolQualificationMetricCriterion(purpose: .implementationCorrelation,
                metricDefinitionArtifact: definition.reference, requirementArtifact: requirement.reference,
                referenceValue: nil, comparisonRule: .absolute(maximumError: 0)).canonicalData())
        let policy = try writeQualificationArtifact(root: root, name: "assessment-policy",
            data: ToolQualificationAssessmentPolicy(policyID: "dft-fixture-policy", requirements: [
                .init(caseID: "dft-case", metricID: "result", inputArtifacts: [input.reference], phaseIDs: ["scan"],
                    metricDefinitionArtifact: definition.reference, applicability: .primaryAndOracle,
                    primaryCriterionArtifact: criterion.reference, oracleCriterionArtifact: criterion.reference,
                    agreementCriterionArtifact: agreement.reference)
            ]).canonicalData())
        scope.assessmentPolicyArtifact = policy.reference
        let assessmentBindings = [domain, requirement, definition, criterion, agreement, policy]
        let assessmentInputs = [input.reference] + assessmentBindings.map(\.reference)
        let primaryOriginal = try writeQualificationArtifact(root: root, name: "primary-original",
            data: ToolQualificationCaseExecution(caseID: "dft-case", executionID: "dft-primary",
                producer: toolProducer, executableArtifact: tool.reference, inputArtifacts: [input.reference],
                phaseIDs: ["scan"], metricPhaseIDs: ["result": ["scan"]],
                metricDefinitionArtifacts: ["result": definition.reference],
                modelReceiptArtifacts: [], observedMetrics: ["result": 1]).canonicalData(), producer: toolProducer)
        let oracleOriginal = try writeQualificationArtifact(root: root, name: "oracle-original",
            data: ToolQualificationCaseExecution(caseID: "dft-case", executionID: "dft-oracle",
                producer: oracleProducer, executableArtifact: oracleTool.reference, inputArtifacts: [input.reference],
                phaseIDs: ["scan"], metricPhaseIDs: ["result": ["scan"]],
                metricDefinitionArtifacts: ["result": definition.reference],
                modelReceiptArtifacts: [], observedMetrics: ["result": 1]).canonicalData(), producer: oracleProducer)
        let passingCase = ToolQualificationCaseOutcome(
            caseID: "dft-case",
            originalExecutionArtifact: primaryOriginal.reference,
            coverageTags: ["scan"],
            comparisons: [
                ToolQualificationMetricComparison(
                    metricID: "result",
                    observed: 1,
                    expected: 1,
                    criterionArtifact: criterion.reference
                ),
            ]
        )
        let oracleCase = ToolQualificationCaseOutcome(caseID: passingCase.caseID,
            originalExecutionArtifact: oracleOriginal.reference,
            coverageTags: passingCase.coverageTags, comparisons: passingCase.comparisons)
        let corpus = try writeQualificationArtifact(
            root: root,
            name: "corpus-result",
            data: ToolCorpusQualificationResult(
                resultID: "dft-corpus-result",
                qualificationID: "dft-process-qualification",
                toolID: toolID,
                scope: scope,
                issuer: issuer,
                inputArtifacts: assessmentInputs,
                outputArtifacts: [output.reference, primaryOriginal.reference],
                cases: [passingCase],
                checkedAt: checkedAt
            ).canonicalData(),
            producer: issuer
        )
        let oracle = try writeQualificationArtifact(
            root: root,
            name: "oracle-result",
            data: ToolOracleQualificationResult(
                resultID: "dft-oracle-result",
                qualificationID: "dft-process-qualification",
                primaryToolID: implementationID,
                oracleToolID: "independent-dft-oracle",
                scope: scope,
                issuer: issuer,
                inputArtifacts: assessmentInputs,
                primaryOutputArtifacts: [output.reference, primaryOriginal.reference],
                oracleOutputArtifacts: [oracleOutput.reference, oracleOriginal.reference],
                cases: [
                    ToolOracleCaseComparison(
                        caseID: "dft-case",
                        primary: passingCase,
                        oracle: oracleCase,
                        agreementComparisons: [
                            ToolOracleMetricComparison(
                                metricID: "result",
                                primaryObserved: 1,
                                oracleObserved: 1,
                                criterionArtifact: agreement.reference
                            ),
                        ]
                    ),
                ],
                checkedAt: checkedAt
            ).canonicalData(),
            producer: issuer
        )
        let health = try writeQualificationArtifact(
            root: root,
            name: "health-result",
            data: ToolHealthQualificationResult(
                resultID: "dft-health-result",
                qualificationID: "dft-process-qualification",
                toolID: toolID,
                scope: scope,
                issuer: issuer,
                inputArtifacts: assessmentInputs,
                outputArtifacts: [output.reference],
                checkedAt: checkedAt
            ).canonicalData(),
            producer: issuer
        )
        return (
            request: ToolProcessQualificationEvidenceBuildRequest(
                qualificationID: "dft-process-qualification",
                toolID: toolID,
                scope: scope,
                identityArtifacts: identity,
                corpusResultArtifacts: [corpus.reference],
                oracleResultArtifacts: [oracle.reference],
                healthResultArtifacts: [health.reference],
                inputArtifacts: assessmentInputs,
                outputArtifacts: [output.reference, oracleOutput.reference, primaryOriginal.reference, oracleOriginal.reference],
                qualifiedAt: now.addingTimeInterval(-60),
                expiresAt: now.addingTimeInterval(3_600)
            ),
            bindings: assessmentBindings + [
                tool,
                processProfile,
                pdk,
                ruleDeck,
                oracleTool,
                corpus,
                oracle,
                health,
                input,
                output,
                oracleOutput,
                primaryOriginal,
                oracleOriginal,
            ]
        )
    }

    private func makeRequest(
        root: URL,
        runID: String,
        designArtifact: DFTArtifactBinding,
        designDigest: String,
        cellLibraryReference: DFTCellLibraryReference? = nil,
        additionalInputBindings: [DFTArtifactBinding] = [],
        pdkArtifact: DFTArtifactBinding? = nil
    ) throws -> DFTRequest {
        let constraints = try writeArtifact(
            root: root,
            path: "constraints.sdc",
            artifactID: "constraints",
            data: Data(
                """
                create_clock -name scan_clk -period 10 [get_ports scan_clk]
                set_case_analysis 1 [get_ports test_mode]
                set_case_analysis 1 [get_ports scan_en]
                """.utf8
            ),
            kind: .constraint,
            format: .sdc,
            role: .input
        )
        let pdk: DFTArtifactBinding
        if let pdkArtifact {
            pdk = pdkArtifact
        } else {
            pdk = try writeArtifact(
                root: root,
                path: "pdk.json",
                artifactID: "pdk",
                data: Data(Self.pdkManifest.utf8),
                kind: .technology,
                role: .input
            )
        }
        var inputBindings = [designArtifact, constraints, pdk] + additionalInputBindings
        var seenBindings = Set<DFTArtifactBinding>()
        inputBindings = inputBindings.filter { seenBindings.insert($0).inserted }
        return DFTRequest(
            runID: runID,
            inputBindings: inputBindings,
            design: LogicDesignReference(
                artifact: designArtifact.reference,
                topDesignName: "top",
                designDigest: designDigest
            ),
            constraints: DFTConstraintReference(
                artifact: constraints.reference,
                modeIDs: ["test"]
            ),
            pdk: try PDKReference(
                manifest: pdk.reference,
                manifestLocator: try pdk.flowArtifactBinding().localLocator(),
                processID: "fixture-process",
                version: "1"
            ),
            cellLibrary: cellLibraryReference,
            operation: .scanInsertion,
            scanArchitecture: DFTScanArchitecture(
                name: "core-scan",
                clocks: [
                    DFTScanClock(
                        id: "clk",
                        signalName: "scan_clk",
                        periodNanoseconds: 10
                    ),
                ],
                domains: [
                    DFTScanDomain(
                        id: "core",
                        clockID: "clk",
                        chainCount: 1,
                        estimatedElementCount: 2
                    ),
                ],
                scanEnableSignal: "scan_en",
                testModeSignal: "test_mode"
            ),
            insertionPolicy: DFTScanInsertionPolicy(scanCellName: "SDFF")
        )
    }

    private func makeContext(
        root: URL,
        runID: String,
        approval: FlowApprovalRecord? = nil
    ) async throws -> FlowExecutionContext {
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.prepareRun(runID: runID, requireNew: false)
        do {
            let existing = try await store.loadRunLedger(runID: runID)
            if let approval, !existing.approvals.contains(approval) {
                _ = try await FlowRunLedgerCoordinator(persistence: store).update(runID: runID) {
                    $0.approvals.removeAll { $0.stageID == approval.stageID }
                    $0.approvals.append(approval)
                }
            }
        } catch FlowRunLedgerPersistenceError.resumeTargetNotFound {
            let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
            let manifest = try FlowRunManifest(
                runID: runID,
                status: .created,
                actor: FlowRunActor(kind: .system, identifier: "test"),
                createdAt: timestamp,
                updatedAt: timestamp
            )
            try await store.saveRunLedger(
                FlowRunLedger(
                    runID: runID,
                    runManifest: manifest,
                    stages: [],
                    approvals: approval.map { [$0] } ?? []
                )
            )
        }
        return FlowExecutionContext(
            workspaceID: try FlowWorkspaceID(rawValue: "dft-flow-stage-tests"),
            runID: runID,
            infrastructure: store,
            toolRegistry: ToolRegistry(),
            healthResults: [:]
        )
    }

    private func writeArtifact(
        root: URL,
        path: String,
        artifactID: String,
        data: Data,
        kind: ArtifactKind,
        format: ArtifactFormat = .json,
        role: ArtifactRole = .output,
        producer: ProducerIdentity? = nil
    ) throws -> DFTArtifactBinding {
        try dftBinding(
            from: writeFlowArtifact(
                root: root,
                path: path,
                artifactID: artifactID,
                data: data,
                kind: kind,
                format: format,
                role: role,
                producer: producer
            )
        )
    }

    private func writeFlowArtifact(
        root: URL,
        path: String,
        artifactID: String,
        data: Data,
        kind: ArtifactKind,
        format: ArtifactFormat = .json,
        role: ArtifactRole = .output,
        producer: ProducerIdentity? = nil
    ) throws -> FlowArtifactBinding {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
        return try StageArtifactReferenceBuilder().reference(
            for: url,
            projectRoot: root,
            artifactID: artifactID,
            role: role,
            kind: kind,
            format: format,
            producer: producer
        )
    }

    private func writeQualificationArtifact(
        root: URL,
        name: String,
        data: Data? = nil,
        producer: ProducerIdentity? = nil
    ) throws -> FlowArtifactBinding {
        try writeFlowArtifact(
            root: root,
            path: "qualification/\(name).json",
            artifactID: "qualification-\(name)",
            data: data ?? Data("artifact:\(name)".utf8),
            kind: .evidence,
            producer: producer
        )
    }

    private func dftBinding(
        from binding: FlowArtifactBinding
    ) throws -> DFTArtifactBinding {
        try DFTArtifactBinding(
            logicalID: binding.logicalID,
            reference: binding.reference,
            availability: binding.availability
        )
    }

    private func localArtifactURL(
        for binding: FlowArtifactBinding,
        root: URL
    ) throws -> URL {
        guard case .local(let artifactID, let rootID, let relativePath) = binding.availability else {
            throw DFTFlowStageExecutorTestError.expectedLocalAvailability(binding.logicalID)
        }
        guard artifactID == binding.reference.id else {
            throw DFTFlowStageExecutorTestError.availabilityIdentityMismatch(binding.logicalID)
        }
        guard rootID == XcircuiteWorkspaceStore.workspaceArtifactRootID else {
            throw DFTFlowStageExecutorTestError.unexpectedArtifactRoot(rootID.rawValue)
        }
        return root.appending(path: relativePath.stringValue)
    }

    private func isExactLocalBinding(_ binding: FlowArtifactBinding) -> Bool {
        guard case .local(let artifactID, let rootID, _) = binding.availability else {
            return false
        }
        return artifactID == binding.reference.id
            && rootID == XcircuiteWorkspaceStore.workspaceArtifactRootID
    }

    private func makeGateSnapshot() -> LogicDesignSnapshot {
        let cells = (0..<2).map { index in
            GateCell(
                id: "cell-\(index)",
                type: "DFF",
                instanceName: "u_ff\(index)",
                pins: [
                    GatePin(id: "pin-\(index)-d", name: "D", direction: .input, netID: "d-\(index)"),
                    GatePin(id: "pin-\(index)-q", name: "Q", direction: .output, netID: "q-\(index)"),
                    GatePin(id: "pin-\(index)-clk", name: "CLK", direction: .input, netID: "clk"),
                ]
            )
        }
        let ports = [
            RTLPort(id: "port-clk", name: "clk", direction: .input),
            RTLPort(id: "port-d0", name: "d0", direction: .input),
            RTLPort(id: "port-d1", name: "d1", direction: .input),
        ]
        return LogicDesignSnapshot(
            rtl: RTLDesign(topModuleName: "top"),
            gate: GateDesign(
                topModuleName: "top",
                modules: [
                    GateModule(
                        id: "module-top",
                        name: "top",
                        ports: ports,
                        portBindings: [
                            GatePortBinding(portID: "port-clk", netID: "clk"),
                            GatePortBinding(portID: "port-d0", netID: "d-0"),
                            GatePortBinding(portID: "port-d1", netID: "d-1"),
                        ],
                        cells: cells,
                        nets: [
                            GateNet(id: "d-0", name: "d0"),
                            GateNet(id: "d-1", name: "d1"),
                            GateNet(id: "q-0", name: "q0"),
                            GateNet(id: "q-1", name: "q1"),
                            GateNet(id: "clk", name: "scan_clk"),
                        ]
                    ),
                ]
            )
        )
    }

    private func makeCellLibraryManifest(
        pdkDigest: String = String(repeating: "e", count: 64)
    ) -> DFTCellLibraryManifest {
        DFTCellLibraryManifest(
            processID: "fixture-process",
            version: "1",
            pdkDigest: pdkDigest,
            bindings: [
                DFTCellLibraryBinding(
                    bindingID: "dff-to-sdff",
                    functionalCellType: "DFF",
                    scanCellType: "SDFF",
                    dataPinName: "D",
                    outputPinName: "Q",
                    clockPinNames: ["CLK"],
                    scanInPinName: "SI",
                    scanEnablePinName: "SE",
                    testModePinName: "TM",
                    legalReplacementGroup: "scan-flops"
                ),
            ],
            evidenceProvenance: DFTEvidenceProvenance(
                status: .corpusObserved,
                corpusRevision: "fixture-m2",
                notes: ["Fixture binding for native scan insertion testing."]
            )
        )
    }

    private static let pdkManifest = """
    {
      "assets": [
        {
          "assetID": "models",
          "cornerIDs": ["tt"],
          "format": "SPICE",
          "kind": "model",
          "metadata": {},
          "path": "models.spice",
          "required": true,
          "role": "model"
        }
      ],
      "corners": [
        {
          "assetIDs": ["models"],
          "cornerID": "tt",
          "pvt": {
            "process": {"name": "tt", "nominal": true},
            "temperatureCelsius": 25,
            "voltage": 1
          },
          "viewMappings": {"spice": "models"}
        }
      ],
      "crossViewMappings": [
        {
          "assetID": "models",
          "cornerIDs": ["tt"],
          "deviceIDs": ["nmos"],
          "layerIDs": ["active"],
          "logicalNames": [],
          "mappingID": "canonical",
          "physicalNames": [],
          "view": "spice"
        }
      ],
      "devices": [
        {
          "aliases": [],
          "deviceID": "nmos",
          "extractionRecognition": {
            "extractorKeys": ["mos.nmos"],
            "layerIDs": ["active"],
            "markerNames": []
          },
          "modelName": "nmos",
          "parameterNames": [],
          "terminals": [
            {"name": "D", "order": 0, "role": "output"},
            {"name": "G", "order": 1, "role": "input"},
            {"name": "S", "order": 2, "role": "output"}
          ]
        }
      ],
      "layers": [
        {
          "aliases": [],
          "isRoutingLayer": false,
          "layerID": "active",
          "name": "ACTIVE",
          "number": 1,
          "purpose": "diffusion"
        }
      ],
      "metadata": {"source": "semantic-fixture"},
      "processID": "fixture-process",
      "schemaVersion": 1,
      "version": "1"
    }
    """

    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "dft-flow-executor-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private static let cellTimingLibrary = """
    library (fixture) {
      time_unit : "1ns";
      capacitive_load_unit (1, pf);
      cell (SDFF) {
        ff (IQ, IQN) {
          next_state : "D";
          clocked_on : "CLK";
        }
        pin (D) { direction : input; }
        pin (CLK) { direction : input; }
        pin (SI) { direction : input; }
        pin (SE) { direction : input; }
        pin (TM) { direction : input; }
        pin (Q) {
          direction : output;
          function : "IQ";
          timing () {
            related_pin : "CLK";
            timing_type : rising_edge;
            timing_sense : positive_unate;
            cell_rise (t) { index_1 ("0.1"); index_2 ("0.0"); values ("0.1"); }
            cell_fall (t) { index_1 ("0.1"); index_2 ("0.0"); values ("0.1"); }
            rise_transition (t) { index_1 ("0.1"); index_2 ("0.0"); values ("0.1"); }
            fall_transition (t) { index_1 ("0.1"); index_2 ("0.0"); values ("0.1"); }
          }
        }
      }
    }
    """

    private func removeRoot(_ root: URL) {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove temporary root: \(error.localizedDescription)")
        }
    }
}
