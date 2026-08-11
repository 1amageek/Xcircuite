import CircuiteFoundation
import DesignFlowKernel
import Foundation
import LogicEngineCore
import LogicIR
import LogicLowering
import LogicEvidence
import LogicSimulation
import LogicSynthesis
import PDKCore
import RTLVerificationCore
import Testing
import TimingCore
import ToolQualification
@testable import Xcircuite

@Suite("LogicEngine flow stage executors")
struct LogicEngineFlowStageExecutorTests {
    @Test("evidence validation blocks release without process evidence", .timeLimit(.minutes(1)))
    func evidenceValidationRequiresProcessEvidence() async throws {
        let root = try makeRoot(name: "logic-evidence-validation-stage")
        defer { removeRoot(root) }
        let report = LogicEvidenceReport(
            suiteID: "validation-suite",
            implementationID: "native-logic-engine",
            implementationVersion: "1",
            state: .oracleCorrelated,
            evaluations: [LogicEvidenceCaseEvaluation(
                caseID: "case",
                observedStatus: .completed,
                observedDiagnosticCodes: [],
                observedArtifactIDs: ["logic-report"],
                mismatches: []
            )],
            blockers: ["process_qualification_required"],
            oracleCorrelation: LogicEvidenceOracleCorrelationReport(
                suiteID: "validation-suite",
                nativeImplementationID: "native-logic-engine",
                oracleImplementationID: "reference-oracle",
                matchedCaseIDs: ["case"]
            )
        )
        let reportReference = try writeJSON(
            report,
            name: "logic-evidence-validation-report.json",
            root: root,
            kind: .report
        )
        let context = try await makeContext(root: root, runID: "logic-evidence-validation-stage")
        let result = try await LogicEvidenceValidationFlowStageExecutor(
            reportInput: .path(reportReference.path)
        ).execute(
            stage: FlowStageDefinition(stageID: "logic.evidence-validation", displayName: "Logic evidence validation"),
            context: context
        )

        #expect(result.status == .blocked)
        #expect(
            result.diagnostics.contains { $0.code == "LOGIC_EVIDENCE_VALIDATION_PROCESS_REQUIRED" },
            "Diagnostics: \(result.diagnostics)"
        )
        #expect(result.artifacts.contains { $0.artifactID == "logic-evidence-validation-result" })
    }

    @Test("evidence validation rejects a forged release report", .timeLimit(.minutes(1)))
    func evidenceValidationRejectsForgedReleaseReport() async throws {
        let root = try makeRoot(name: "logic-evidence-validation-forged-report")
        defer { removeRoot(root) }
        let report = LogicEvidenceReport(
            suiteID: "validation-suite",
            implementationID: "native-logic-engine",
            implementationVersion: "1",
            state: .oracleCorrelated,
            evaluations: [LogicEvidenceCaseEvaluation(
                caseID: "case",
                observedStatus: .completed,
                observedDiagnosticCodes: [],
                observedArtifactIDs: ["logic-report"],
                mismatches: []
            )]
        )
        let reportReference = try writeJSON(
            report,
            name: "forged-logic-evidence-validation-report.json",
            root: root,
            kind: .report
        )
        let context = try await makeContext(root: root, runID: "logic-evidence-validation-forged-report")
        let result = try await LogicEvidenceValidationFlowStageExecutor(
            reportInput: .path(reportReference.path)
        ).execute(
            stage: FlowStageDefinition(stageID: "logic.evidence-validation", displayName: "Logic evidence validation"),
            context: context
        )

        #expect(result.status == .failed)
        #expect(result.diagnostics.contains { $0.code == "LOGIC_EVIDENCE_VALIDATION_ARTIFACT_INVALID" })
    }

    @Test("lowering stage converts a canonical RTL snapshot into an execution artifact", .timeLimit(.minutes(1)))
    func loweringStageExecutor() async throws {
        let root = try makeRoot(name: "logic-lowering-stage")
        defer { removeRoot(root) }
        let snapshot = try LogicDesignSnapshotCodec.finalized(LogicDesignSnapshot(
            rtl: RTLDesign(
                topModuleName: "flow_top",
                modules: [RTLModule(
                    id: "module-top",
                    name: "flow_top",
                    ports: [
                        RTLPort(id: "a", name: "a", direction: .input),
                        RTLPort(id: "y", name: "y", direction: .output),
                    ],
                    assignments: [RTLAssignment(
                        id: "assignment-y",
                        target: .identifier("y"),
                        value: .identifier("a")
                    )]
                )]
            )
        ))
        let snapshotReference = try writeJSON(snapshot, name: "rtl-snapshot.json", root: root, kind: .rtl)
        let snapshotDigest = try #require(snapshot.designDigest)
        let request = LogicLoweringRequest(
            runID: "logic-lowering-stage",
            inputBindings: [try snapshotReference.logicArtifactBinding()],
            design: LogicDesignReference(
                artifact: snapshotReference.reference,
                topDesignName: "flow_top",
                designDigest: snapshotDigest
            )
        )
        let requestPath = try writeRequest(request, name: "lowering-request.json", root: root)
        let context = try await makeContext(root: root, runID: request.runID)
        let result = try await LogicLoweringFlowStageExecutor(
            requestInput: .path(requestPath)
        ).execute(
            stage: FlowStageDefinition(stageID: "logic.lower", displayName: "Logic lowering"),
            context: context
        )

        #expect(result.status == .succeeded, "Diagnostics: \(result.diagnostics)")
        #expect(result.artifacts.contains { $0.artifactID == "logic-execution-design" })
        #expect(result.artifacts.contains { $0.artifactID == "logic-lowering-result" })
    }

    @Test("simulation stage executes the native engine and persists artifacts", .timeLimit(.minutes(1)))
    func simulationStageExecutor() async throws {
        let root = try makeRoot(name: "logic-simulation-stage")
        defer { removeRoot(root) }
        let designReference = try writeDesign(to: root)
        let stimulusReference = try writeStimulus(to: root)
        let request = LogicSimulationRequest(
            runID: "logic-simulation-stage",
            inputBindings: [
                try designReference.binding.logicArtifactBinding(),
                try stimulusReference.logicArtifactBinding(),
            ],
            design: designReference.design,
            stimulus: try stimulusReference.logicArtifactBinding()
        )
        let requestPath = try writeRequest(request, name: "simulation-request.json", root: root)
        let context = try await makeContext(root: root, runID: request.runID)
        let result = try await LogicSimulationFlowStageExecutor(
            requestInput: .path(requestPath)
        ).execute(
            stage: FlowStageDefinition(stageID: "logic.simulate", displayName: "Logic simulation"),
            context: context
        )

        #expect(result.status == .succeeded)
        #expect(result.gates.contains { $0.status == .passed })
        #expect(result.artifacts.contains { $0.artifactID == "logic-waveform" })
        #expect(result.artifacts.contains { $0.artifactID == "logic-simulation-result" })
    }

    @Test("simulation stage preserves signed arithmetic semantics", .timeLimit(.minutes(1)))
    func signedSimulationStageExecutor() async throws {
        let root = try makeRoot(name: "logic-signed-simulation-stage")
        defer { removeRoot(root) }
        let document = LogicDesignDocument(
            topDesignName: "signed_flow_top",
            ports: [
                LogicPort(name: "a", direction: .input, width: 4),
                LogicPort(name: "b", direction: .input, width: 2),
                LogicPort(name: "sum", direction: .output, width: 4),
            ],
            signals: [
                LogicSignal(name: "a", width: 4, isSigned: true),
                LogicSignal(name: "b", width: 2, isSigned: true),
                LogicSignal(name: "sum", width: 4, isSigned: true),
            ],
            nodes: [LogicNode(
                id: "signed-add",
                kind: .add,
                inputs: ["a", "b"],
                outputs: ["sum"],
                parameters: ["signed": "true"]
            )]
        )
        let designReference = try writeJSON(document, name: "signed-design.json", root: root, kind: .netlist)
        let design = LogicDesignReference(
            artifact: designReference.reference,
            topDesignName: document.topDesignName,
            canonicalDesignDigest: designReference.digest
        )
        let stimulus = LogicStimulusDocument(
            events: [LogicStimulusEvent(time: 0, assignments: [
                "a": try LogicVector(string: "1100"),
                "b": try LogicVector(string: "01"),
            ])],
            assertions: [LogicAssertion(
                id: "signed-sum",
                time: 0,
                signal: "sum",
                expected: try LogicVector(string: "1101")
            )]
        )
        let stimulusReference = try writeJSON(stimulus, name: "signed-stimulus.json", root: root, kind: .testPattern)
        let request = LogicSimulationRequest(
            runID: "logic-signed-simulation-stage",
            inputBindings: [
                try designReference.logicArtifactBinding(),
                try stimulusReference.logicArtifactBinding(),
            ],
            design: design,
            stimulus: try stimulusReference.logicArtifactBinding()
        )
        let requestPath = try writeRequest(request, name: "signed-simulation-request.json", root: root)
        let context = try await makeContext(root: root, runID: request.runID)
        let result = try await LogicSimulationFlowStageExecutor(
            requestInput: .path(requestPath)
        ).execute(
            stage: FlowStageDefinition(stageID: "logic.simulate", displayName: "Logic simulation"),
            context: context
        )

        #expect(result.status == .succeeded)
        #expect(result.artifacts.contains { $0.artifactID == "logic-waveform" })
        #expect(result.artifacts.contains { $0.artifactID == "logic-simulation-result" })
    }

    @Test("synthesis stage preserves equivalence-required provenance", .timeLimit(.minutes(1)))
    func synthesisStageExecutor() async throws {
        let root = try makeRoot(name: "logic-synthesis-stage")
        defer { removeRoot(root) }
        let designReference = try writeDesign(to: root)
        let library = try writeTextJSON(
            "{\"schemaVersion\":1,\"libraryName\":\"flow-stage\",\"cells\":[{\"name\":\"AND2_X1\",\"kind\":\"and\",\"inputCount\":2,\"area\":1.0,\"power\":0.1,\"driveStrength\":1}]}",
            name: "logic-cells.json",
            root: root,
            kind: .timingLibrary
        )
        let constraints = try writeTextJSON(
            "{\"schemaVersion\":1,\"maximumArea\":2.0}",
            name: "logic-constraints.json",
            root: root,
            kind: .constraint
        )
        let pdk = try writeTextJSON(
            "{\"processID\":\"fixture\",\"version\":\"1\"}",
            name: "pdk.json",
            root: root,
            kind: .technology
        )
        let pdkDigest = pdk.digest.hexadecimalValue
        let request = LogicSynthesisRequest(
            runID: "logic-synthesis-stage",
            inputBindings: [try designReference.binding.logicArtifactBinding()],
            design: designReference.design,
            libraries: [TimingLibraryReference(
                artifact: try library.timingArtifactBinding(),
                cornerIDs: ["typical"]
            )],
            constraints: try constraints.logicArtifactBinding(),
            pdk: PDKReference(
                manifest: pdk.reference,
                manifestLocator: try pdk.localLocator(),
                processID: "fixture",
                version: "1",
                digest: pdkDigest
            )
        )
        let requestPath = try writeRequest(request, name: "synthesis-request.json", root: root)
        let context = try await makeContext(
            root: root,
            runID: request.runID,
            retaining: [designReference.binding, library, constraints, pdk]
        )
        let result = try await LogicSynthesisFlowStageExecutor(
            requestInput: .path(requestPath)
        ).execute(
            stage: FlowStageDefinition(stageID: "logic.synthesize", displayName: "Logic synthesis"),
            context: context
        )

        #expect(result.status == .succeeded)
        #expect(result.artifacts.contains { $0.artifactID == "mapped-design" })
        #expect(result.artifacts.contains { $0.artifactID == "logic-synthesis-provenance" })
        #expect(result.artifacts.contains { $0.artifactID == "logic-equivalence-request" })
        #expect(result.artifacts.contains { $0.artifactID == "logic-synthesis-result" })
    }

    @Test("logic stage output projection rejects missing and stale semantic IDs")
    func logicOutputProjectionRejectsIncompleteMapping() async throws {
        let root = try makeRoot(name: "logic-output-projection")
        defer { removeRoot(root) }
        let returned = try writeTextJSON(
            "{\"returned\":true}",
            name: "returned.json",
            root: root,
            kind: .report
        )
        let stale = try writeTextJSON(
            "{\"stale\":true}",
            name: "stale.json",
            root: root,
            kind: .report
        )
        let binding = try returned.logicArtifactBinding()
        let context = try await makeContext(root: root, runID: "logic-output-projection")
        let producer = try ProducerIdentity(
            kind: .engine,
            identifier: "logic-output-projection",
            version: "1.0.0"
        )

        #expect(
            throws: LogicArtifactFlowBindingError.missingLogicalID(
                artifactID: returned.reference.id.description
            )
        ) {
            try LogicEngineStageExecutionSupport().logicArtifactBindings(
                [binding],
                logicalIDsByReference: [:],
                producer: producer,
                context: context
            )
        }
        #expect(
            throws: LogicArtifactFlowBindingError.staleLogicalIDProjection(
                logicalID: "stale-output"
            )
        ) {
            try LogicEngineStageExecutionSupport().logicArtifactBindings(
                [binding],
                logicalIDsByReference: [stale.reference: "stale-output"],
                producer: producer,
                context: context
            )
        }
    }

    @Test("synthesis attests the exact candidate request and prerequisites", .timeLimit(.minutes(1)))
    func synthesisCandidateAttestation() async throws {
        let root = try makeRoot(name: "logic-synthesis-candidate-attestation")
        defer { removeRoot(root) }
        let runID = "logic-synthesis-candidate-attestation"
        let stageID = "logic.synthesize"
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let designReference = try writeDesign(to: root)
        let library = try writeTextJSON(
            "{\"schemaVersion\":1,\"libraryName\":\"candidate\",\"cells\":[{\"name\":\"AND2_X1\",\"kind\":\"and\",\"inputCount\":2,\"area\":1.0,\"power\":0.1,\"driveStrength\":1}]}",
            name: "candidate-logic-cells.json",
            root: root,
            kind: .timingLibrary
        )
        let constraints = try writeTextJSON(
            "{\"schemaVersion\":1,\"maximumArea\":2.0}",
            name: "candidate-logic-constraints.json",
            root: root,
            kind: .constraint
        )
        let pdk = try writeTextJSON(
            "{\"processID\":\"fixture\",\"version\":\"1\"}",
            name: "candidate-pdk.json",
            root: root,
            kind: .technology
        )
        let request = LogicSynthesisRequest(
            runID: runID,
            inputBindings: [try designReference.binding.logicArtifactBinding()],
            design: designReference.design,
            libraries: [TimingLibraryReference(
                artifact: try library.timingArtifactBinding(),
                cornerIDs: ["typical"]
            )],
            constraints: try constraints.logicArtifactBinding(),
            pdk: PDKReference(
                manifest: pdk.reference,
                manifestLocator: try pdk.localLocator(),
                processID: "fixture",
                version: "1",
                digest: pdk.digest.hexadecimalValue
            )
        )
        let requestBinding = try writeJSON(
            request,
            name: "candidate-synthesis-request.json",
            root: root,
            kind: .request
        )
        let exactInputs = [
            requestBinding,
            designReference.binding,
            library,
            constraints,
            pdk,
        ]
        let commitReceipt = try await store.persistProjectArtifact(
            content: Data("{\"candidate\":\"committed\"}".utf8),
            logicalID: "logic-synthesis-commit-receipt",
            relativePath: try ArtifactRelativePath(segments: [
                ".xcircuite", "candidate-verification-contexts", runID,
                "commit-receipt.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .evidence,
                format: .json
            ),
            mode: .immutable
        )
        let candidateRevision = DesignRevisionReference(
            databaseID: try DesignDatabaseID(high: 301, low: 1),
            revisionID: DesignRevisionID(high: 301, low: 2)
        )
        let semanticGraphDigest = try ContentDigest(
            algorithm: .sha256,
            hexadecimalValue: String(repeating: "a", count: 64)
        )
        let verificationContext = XcircuiteCandidateVerificationContext(
            runID: runID,
            stageID: stageID,
            evidenceType: "logic-synthesis-evidence",
            candidateRevision: candidateRevision,
            semanticGraphDigest: semanticGraphDigest,
            commitReceipt: commitReceipt.reference,
            inputDeclarations: exactInputs.map {
                .artifact($0.reference)
            },
            canonicalResultLogicalID: "logic-synthesis-result",
            attestationLogicalID: "logic.synthesize-candidate-attestation",
            maximumArtifactByteCount: 1_048_576
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let contextBinding = try await store.persistProjectArtifact(
            content: encoder.encode(verificationContext),
            logicalID: try XcircuiteCandidateVerificationContext.logicalID(
                for: stageID
            ),
            relativePath: try ArtifactRelativePath(segments: [
                ".xcircuite", "candidate-verification-contexts", runID,
                stageID, "context.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .evidence,
                format: .json
            ),
            mode: .immutable
        )
        let runtime = try await QualifiedToolFixtures.runtime(
            executors: [LogicSynthesisFlowStageExecutor(
                requestInput: .artifact(requestBinding)
            )],
            descriptors: [LogicToolDescriptors.synthesis()],
            projectRoot: root
        )
        let manifest = try await store.loadManifest()

        let result = try await runtime.run(request: FlowOperationRequest(
            workspaceID: try FlowWorkspaceID(rawValue: manifest.identity.projectID),
            runID: runID,
            intent: "Verify exact candidate synthesis inputs",
            stages: [FlowStageDefinition(
                stageID: stageID,
                displayName: "Candidate logic synthesis"
            )],
            stageInputs: [FlowStageInputBinding(
                stageID: stageID,
                artifacts: [contextBinding] + exactInputs
            )]
        ))

        #expect(result.status == .succeeded)
        let stage = try #require(result.stages.first)
        let attestationBinding = try #require(stage.artifacts.first {
            $0.logicalID == verificationContext.attestationLogicalID
        })
        let attestation = try JSONDecoder().decode(
            FlowCandidateStageAttestation.self,
            from: await store.loadArtifactContent(for: attestationBinding)
        )
        try FlowCandidateStageAttestationValidator().validate(attestation)
        #expect(attestation.candidateRevision == candidateRevision)
        #expect(attestation.semanticGraphDigest == semanticGraphDigest)
        #expect(attestation.commitReceipt == commitReceipt.reference)
        #expect(attestation.inputArtifacts == exactInputs.map(\.reference))
        let consumptionLogicalID = try XcircuiteCandidateVerificationContext
            .consumptionLogicalID(for: stageID)
        #expect(stage.artifacts.contains {
            $0.logicalID == consumptionLogicalID
        })
    }

    @Test(
        "equivalence attests exact inputs resolved from a retained synthesis result",
        .timeLimit(.minutes(1))
    )
    func equivalenceCandidateAttestationResolvesStageOutputs() async throws {
        let root = try makeRoot(name: "logic-equivalence-candidate-attestation")
        defer { removeRoot(root) }
        let runID = "logic-equivalence-candidate-attestation"
        let synthesisStageID = "logic.synthesize"
        let equivalenceStageID = "logic.equivalence"
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let designReference = try writeDesign(to: root)
        let library = try writeTextJSON(
            "{\"schemaVersion\":1,\"libraryName\":\"dynamic-candidate\",\"cells\":[{\"name\":\"AND2_X1\",\"kind\":\"and\",\"inputCount\":2,\"area\":1.0,\"power\":0.1,\"driveStrength\":1}]}",
            name: "dynamic-candidate-cells.json",
            root: root,
            kind: .timingLibrary
        )
        let constraints = try writeTextJSON(
            "{\"schemaVersion\":1,\"maximumArea\":2.0}",
            name: "dynamic-candidate-constraints.json",
            root: root,
            kind: .constraint
        )
        let pdk = try writeTextJSON(
            "{\"processID\":\"fixture\",\"version\":\"1\"}",
            name: "dynamic-candidate-pdk.json",
            root: root,
            kind: .technology
        )
        let synthesisRequest = LogicSynthesisRequest(
            runID: runID,
            inputBindings: [try designReference.binding.logicArtifactBinding()],
            design: designReference.design,
            libraries: [TimingLibraryReference(
                artifact: try library.timingArtifactBinding(),
                cornerIDs: ["typical"]
            )],
            constraints: try constraints.logicArtifactBinding(),
            pdk: PDKReference(
                manifest: pdk.reference,
                manifestLocator: try pdk.localLocator(),
                processID: "fixture",
                version: "1",
                digest: pdk.digest.hexadecimalValue
            )
        )
        let synthesisRequestBinding = try writeJSON(
            synthesisRequest,
            name: "dynamic-candidate-synthesis-request.json",
            root: root,
            kind: .request
        )
        let commitReceipt = try await store.persistProjectArtifact(
            content: Data("{\"candidate\":\"committed\"}".utf8),
            logicalID: "dynamic-candidate-commit-receipt",
            relativePath: try ArtifactRelativePath(segments: [
                ".xcircuite", "candidate-verification-contexts", runID,
                "commit-receipt.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .evidence,
                format: .json
            ),
            mode: .immutable
        )
        let candidateRevision = DesignRevisionReference(
            databaseID: try DesignDatabaseID(high: 302, low: 1),
            revisionID: DesignRevisionID(high: 302, low: 2)
        )
        let graphDigest = try ContentDigest(
            algorithm: .sha256,
            hexadecimalValue: String(repeating: "b", count: 64)
        )
        let synthesisInputs = [
            synthesisRequestBinding,
            designReference.binding,
            library,
            constraints,
            pdk,
        ]
        let synthesisContext = XcircuiteCandidateVerificationContext(
            runID: runID,
            stageID: synthesisStageID,
            evidenceType: "logic-synthesis-evidence",
            candidateRevision: candidateRevision,
            semanticGraphDigest: graphDigest,
            commitReceipt: commitReceipt.reference,
            inputDeclarations: synthesisInputs.map {
                .artifact($0.reference)
            },
            canonicalResultLogicalID: "logic-synthesis-result",
            attestationLogicalID: "logic.synthesize-candidate-attestation",
            maximumArtifactByteCount: 1_048_576
        )
        let synthesisContextBinding = try await persistVerificationContext(
            synthesisContext,
            store: store
        )

        let requestSelector = XcircuiteFlowInputReference.StageArtifact(
            stageID: synthesisStageID,
            artifactID: "logic.synthesize-logic-artifact-3",
            kind: .request,
            format: .json
        )
        let mappedDesignSelector = XcircuiteFlowInputReference.StageArtifact(
            stageID: synthesisStageID,
            artifactID: "logic.synthesize-logic-artifact-1",
            kind: .netlist,
            format: .json
        )
        let provenanceSelector = XcircuiteFlowInputReference.StageArtifact(
            stageID: synthesisStageID,
            artifactID: "logic.synthesize-logic-artifact-2",
            kind: .report,
            format: .json
        )
        let equivalenceContext = XcircuiteCandidateVerificationContext(
            runID: runID,
            stageID: equivalenceStageID,
            evidenceType: "logic-equivalence-evidence",
            candidateRevision: candidateRevision,
            semanticGraphDigest: graphDigest,
            commitReceipt: commitReceipt.reference,
            inputDeclarations: [
                .stageArtifact(requestSelector),
                .artifact(designReference.binding.reference),
                .stageArtifact(mappedDesignSelector),
                .stageArtifact(provenanceSelector),
                .artifact(pdk.reference),
            ],
            canonicalResultLogicalID: "logic-equivalence-result",
            attestationLogicalID: "logic.equivalence-candidate-attestation",
            maximumArtifactByteCount: 1_048_576
        )
        let equivalenceContextBinding = try await persistVerificationContext(
            equivalenceContext,
            store: store
        )
        let runtime = try await QualifiedToolFixtures.runtime(
            executors: [
                LogicSynthesisFlowStageExecutor(
                    requestInput: .artifact(synthesisRequestBinding)
                ),
                LogicEquivalenceFlowStageExecutor(
                    requestInput: .stageArtifact(requestSelector)
                ),
            ],
            descriptors: [
                LogicToolDescriptors.synthesis(),
                LogicToolDescriptors.equivalence(),
            ],
            projectRoot: root
        )
        let manifest = try await store.loadManifest()

        let result = try await runtime.run(request: FlowOperationRequest(
            workspaceID: try FlowWorkspaceID(
                rawValue: manifest.identity.projectID
            ),
            runID: runID,
            intent: "Verify dynamic candidate equivalence inputs",
            stages: [
                FlowStageDefinition(
                    stageID: synthesisStageID,
                    displayName: "Candidate logic synthesis"
                ),
                FlowStageDefinition(
                    stageID: equivalenceStageID,
                    displayName: "Candidate logic equivalence"
                ),
            ],
            stageInputs: [
                FlowStageInputBinding(
                    stageID: synthesisStageID,
                    artifacts: [synthesisContextBinding] + synthesisInputs
                ),
                FlowStageInputBinding(
                    stageID: equivalenceStageID,
                    artifacts: [
                        equivalenceContextBinding,
                        designReference.binding,
                        pdk,
                    ]
                ),
            ]
        ))

        #expect(result.status == .succeeded)
        let synthesisStage = try #require(result.stages.first {
            $0.stageID == synthesisStageID
        })
        let equivalenceStage = try #require(result.stages.first {
            $0.stageID == equivalenceStageID
        })
        let requestOutput = try #require(synthesisStage.artifacts.first {
            $0.logicalID == requestSelector.artifactID
        })
        let mappedDesignOutput = try #require(synthesisStage.artifacts.first {
            $0.logicalID == mappedDesignSelector.artifactID
        })
        let provenanceOutput = try #require(synthesisStage.artifacts.first {
            $0.logicalID == provenanceSelector.artifactID
        })
        let attestationBinding = try #require(equivalenceStage.artifacts.first {
            $0.logicalID == equivalenceContext.attestationLogicalID
        })
        let attestation = try JSONDecoder().decode(
            FlowCandidateStageAttestation.self,
            from: await store.loadArtifactContent(for: attestationBinding)
        )
        try FlowCandidateStageAttestationValidator().validate(attestation)
        #expect(attestation.inputArtifacts == [
            requestOutput.reference,
            designReference.binding.reference,
            mappedDesignOutput.reference,
            provenanceOutput.reference,
            pdk.reference,
        ])
    }

    @Test("equivalence stage proves mapped synthesis and emits acceptance evidence", .timeLimit(.minutes(1)))
    func equivalenceStageExecutor() async throws {
        let root = try makeRoot(name: "logic-equivalence-stage")
        defer { removeRoot(root) }
        let designReference = try writeDesign(to: root)
        let library = try writeTextJSON(
            "{\"schemaVersion\":1,\"libraryName\":\"flow-stage\",\"cells\":[{\"name\":\"AND2_X1\",\"kind\":\"and\",\"inputCount\":2,\"area\":1.0,\"power\":0.1,\"driveStrength\":1}]}",
            name: "equivalence-cells.json",
            root: root,
            kind: .timingLibrary
        )
        let constraints = try writeTextJSON(
            "{\"schemaVersion\":1,\"maximumArea\":2.0}",
            name: "equivalence-constraints.json",
            root: root,
            kind: .constraint
        )
        let pdk = try writeTextJSON(
            "{\"processID\":\"fixture\",\"version\":\"1\"}",
            name: "equivalence-pdk.json",
            root: root,
            kind: .technology
        )
        let pdkDigest = pdk.digest.hexadecimalValue
        let synthesisRequest = LogicSynthesisRequest(
            runID: "logic-equivalence-stage",
            inputBindings: [try designReference.binding.logicArtifactBinding()],
            design: designReference.design,
            libraries: [TimingLibraryReference(
                artifact: try library.timingArtifactBinding(),
                cornerIDs: ["typical"]
            )],
            constraints: try constraints.logicArtifactBinding(),
            pdk: PDKReference(
                manifest: pdk.reference,
                manifestLocator: try pdk.localLocator(),
                processID: "fixture",
                version: "1",
                digest: pdkDigest
            )
        )
        let synthesisRequestPath = try writeRequest(
            synthesisRequest,
            name: "equivalence-synthesis-request.json",
            root: root
        )
        let context = try await makeContext(
            root: root,
            runID: synthesisRequest.runID,
            retaining: [designReference.binding, library, constraints, pdk]
        )
        let synthesisResult = try await LogicSynthesisFlowStageExecutor(
            requestInput: .path(synthesisRequestPath)
        ).execute(
            stage: FlowStageDefinition(stageID: "logic.synthesize", displayName: "Logic synthesis"),
            context: context
        )
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        _ = try await persistTestStageResult(
            synthesisResult,
            runID: synthesisRequest.runID,
            store: store
        )
        let equivalenceRequestReference = try #require(
            synthesisResult.artifacts.first { $0.artifactID == "logic-equivalence-request" }
        )

        let equivalenceResult = try await LogicEquivalenceFlowStageExecutor(
            requestInput: .path(equivalenceRequestReference.path)
        ).execute(
            stage: FlowStageDefinition(stageID: "logic.equivalence", displayName: "Logic equivalence"),
            context: context
        )

        #expect(equivalenceResult.status == .succeeded)
        #expect(equivalenceResult.gates.contains { $0.gateID == "logic.equivalence" && $0.status == .passed })
        #expect(equivalenceResult.artifacts.contains { $0.artifactID == "rtl-verification-report" })
        #expect(equivalenceResult.artifacts.contains { $0.artifactID == "logic-equivalence-evidence" })
        #expect(equivalenceResult.artifacts.contains { $0.artifactID == "logic-synthesis-acceptance" })
        #expect(equivalenceResult.artifacts.contains { $0.artifactID == "logic-equivalence-audit" })
        let auditURL = root
            .appending(path: ".xcircuite/runs/logic-equivalence-stage/stages/logic.equivalence/audit/logic-equivalence-audit.json")
        let audit = try JSONDecoder().decode(
            RTLVerificationStageAuditRecord.self,
            from: Data(contentsOf: auditURL)
        )
        #expect(audit.artifactIDs.allSatisfy { !$0.hasPrefix("acceptance_state_") })
        #expect(audit.nextActions.allSatisfy { !$0.hasPrefix("acceptance_state_") })

        let resumedResult = try await LogicEquivalenceFlowStageExecutor(
            requestInput: .path(equivalenceRequestReference.path),
            engine: UnexpectedRTLVerificationExecution()
        ).execute(
            stage: FlowStageDefinition(stageID: "logic.equivalence", displayName: "Logic equivalence"),
            context: context
        )

        #expect(resumedResult.status == .succeeded)
        #expect(resumedResult.gates.contains { $0.gateID == "logic.equivalence" && $0.status == .passed })
        #expect(resumedResult.artifacts.contains { $0.artifactID == "logic-equivalence-audit" })
    }

    private func writeDesign(to root: URL) throws -> LogicDesignFixture {
        let document = LogicDesignDocument(
            topDesignName: "flow_top",
            ports: [
                LogicPort(name: "a", direction: .input),
                LogicPort(name: "b", direction: .input),
                LogicPort(name: "y", direction: .output),
            ],
            signals: [LogicSignal(name: "a"), LogicSignal(name: "b"), LogicSignal(name: "y")],
            nodes: [LogicNode(id: "and0", kind: .and, inputs: ["a", "b"], outputs: ["y"])]
        )
        let reference = try writeJSON(document, name: "design.json", root: root, kind: .netlist)
        return LogicDesignFixture(
            design: LogicDesignReference(
                artifact: reference.reference,
                topDesignName: document.topDesignName,
                canonicalDesignDigest: reference.digest
            ),
            binding: reference
        )
    }

    private func persistVerificationContext(
        _ context: XcircuiteCandidateVerificationContext,
        store: XcircuiteWorkspaceStore
    ) async throws -> FlowArtifactBinding {
        try XcircuiteCandidateVerificationContextValidator().validate(context)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try await store.persistProjectArtifact(
            content: encoder.encode(context),
            logicalID: try XcircuiteCandidateVerificationContext.logicalID(
                for: context.stageID
            ),
            relativePath: try ArtifactRelativePath(segments: [
                ".xcircuite", "candidate-verification-contexts",
                context.runID, context.stageID, "context.json",
            ]),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .evidence,
                format: .json
            ),
            mode: .immutable
        )
    }

    private func writeStimulus(to root: URL) throws -> FlowArtifactBinding {
        let stimulus = LogicStimulusDocument(
            events: [LogicStimulusEvent(
                time: 0,
                assignments: [
                    "a": try LogicVector(string: "1"),
                    "b": try LogicVector(string: "1"),
                ]
            )],
            assertions: [LogicAssertion(
                id: "y",
                time: 0,
                signal: "y",
                expected: try LogicVector(string: "1")
            )]
        )
        return try writeJSON(stimulus, name: "stimulus.json", root: root, kind: .testPattern)
    }

    private func writeRequest<T: Encodable>(_ request: T, name: String, root: URL) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(request)
        try data.write(to: root.appending(path: name), options: .atomic)
        return name
    }

    private func writeJSON<T: Encodable>(
        _ value: T,
        name: String,
        root: URL,
        kind: ArtifactKind
    ) throws -> FlowArtifactBinding {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        try data.write(to: root.appending(path: name), options: .atomic)
        return try StageArtifactReferenceBuilder().reference(
            for: root.appending(path: name),
            projectRoot: root,
            artifactID: name.replacingOccurrences(of: ".json", with: ""),
            role: .input,
            kind: kind,
            format: .json
        )
    }

    private func writeTextJSON(
        _ text: String,
        name: String,
        root: URL,
        kind: ArtifactKind
    ) throws -> FlowArtifactBinding {
        try Data(text.utf8).write(to: root.appending(path: name), options: .atomic)
        return try StageArtifactReferenceBuilder().reference(
            for: root.appending(path: name),
            projectRoot: root,
            artifactID: name.replacingOccurrences(of: ".json", with: ""),
            role: .input,
            kind: kind,
            format: .json
        )
    }

    private func makeContext(
        root: URL,
        runID: String,
        retaining artifacts: [FlowArtifactBinding] = []
    ) async throws -> FlowExecutionContext {
        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: root)
        try await workspaceStore.createWorkspace()
        _ = try await prepareTestRun(runID: runID, store: workspaceStore)
        for artifact in artifacts {
            _ = try await retainTestArtifact(
                artifact,
                runID: runID,
                store: workspaceStore,
                projectRoot: root
            )
        }
        let manifest = try await workspaceStore.loadManifest()
        return FlowExecutionContext(
            workspaceID: try FlowWorkspaceID(rawValue: manifest.identity.projectID),
            runID: runID,
            infrastructure: workspaceStore,
            toolRegistry: ToolRegistry(),
            healthResults: [:]
        )
    }

    private func makeRoot(name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func removeRoot(_ root: URL) {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove temporary root: \(error)")
        }
    }
}

private struct LogicDesignFixture {
    let design: LogicDesignReference
    let binding: FlowArtifactBinding
}

private struct UnexpectedRTLVerificationExecution: RTLVerificationExecuting {
    func execute(
        _ request: RTLVerificationRequest
    ) async throws -> RTLVerificationResult {
        throw LogicExecutionError.invalidArtifact(
            "The equivalence engine must not execute while resuming a valid persisted result."
        )
    }
}
