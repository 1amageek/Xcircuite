import CircuiteFoundation
import DesignFlowKernel
import Testing
@testable import Xcircuite

@Suite("Candidate verification input declarations")
struct XcircuiteCandidateVerificationInputTests {
    @Test("verification artifact logical IDs are stage scoped")
    func derivesDistinctStageScopedLogicalIDs() throws {
        let firstContext = try XcircuiteCandidateVerificationContext
            .logicalID(for: "rtl.lint")
        let secondContext = try XcircuiteCandidateVerificationContext
            .logicalID(for: "logic.synthesize")
        let firstConsumption = try XcircuiteCandidateVerificationContext
            .consumptionLogicalID(for: "rtl.lint")
        let secondConsumption = try XcircuiteCandidateVerificationContext
            .consumptionLogicalID(for: "logic.synthesize")

        #expect(firstContext != secondContext)
        #expect(firstConsumption != secondConsumption)
        #expect(firstContext != firstConsumption)
        try FlowIdentifierValidator().validate(firstContext, kind: .artifactID)
        try FlowIdentifierValidator().validate(secondContext, kind: .artifactID)
        try FlowIdentifierValidator().validate(firstConsumption, kind: .artifactID)
        try FlowIdentifierValidator().validate(secondConsumption, kind: .artifactID)
    }

    @Test("dynamic input source must precede its consumer")
    func validatesStageOrder() throws {
        let selector = XcircuiteFlowInputReference.StageArtifact(
            stageID: "producer",
            artifactID: "mapped-design",
            kind: .netlist,
            format: .json
        )
        let validator = XcircuiteCandidateVerificationInputOrderValidator()

        try validator.validate(
            declarationsByStageID: [
                "consumer": [.stageArtifact(selector)],
            ],
            orderedStageIDs: ["producer", "consumer"]
        )
        do {
            try validator.validate(
                declarationsByStageID: [
                    "consumer": [.stageArtifact(selector)],
                ],
                orderedStageIDs: ["consumer", "producer"]
            )
            Issue.record("A future stage output must not be admitted as an input.")
        } catch let error {
            #expect(error == .sourceNotBeforeConsumer(
                sourceStageID: "producer",
                consumerStageID: "consumer"
            ))
        }
    }

    @Test("candidate dynamic input must name a concrete artifact")
    func rejectsSelectorWithoutArtifactID() throws {
        let context = try makeContext(inputDeclarations: [
            .stageArtifact(.init(
                stageID: "producer",
                kind: .netlist,
                format: .json
            )),
        ])

        do {
            try XcircuiteCandidateVerificationContextValidator().validate(context)
            Issue.record("A candidate selector without an artifact ID must be rejected.")
        } catch let error {
            #expect(error == .stageArtifactMissingArtifactID("producer"))
        }
    }

    @Test("stage selector returns one exact matching binding")
    func selectsExactBinding() throws {
        let mapped = try binding(
            logicalID: "mapped-design",
            digestByte: "11",
            kind: .netlist
        )
        let provenance = try binding(
            logicalID: "synthesis-provenance",
            digestByte: "22",
            kind: .report
        )
        let selected = try XcircuiteStageArtifactBindingSelector().select(
            .init(
                stageID: "producer",
                artifactID: "mapped-design",
                kind: .netlist,
                format: .json
            ),
            from: [mapped, provenance]
        )

        #expect(selected == mapped)
    }

    private func makeContext(
        inputDeclarations: [XcircuiteCandidateVerificationInputDeclaration]
    ) throws -> XcircuiteCandidateVerificationContext {
        XcircuiteCandidateVerificationContext(
            runID: "candidate-input-test",
            stageID: "consumer",
            evidenceType: "candidate-input-evidence",
            candidateRevision: DesignRevisionReference(
                databaseID: try DesignDatabaseID(high: 401, low: 1),
                revisionID: DesignRevisionID(high: 401, low: 2)
            ),
            semanticGraphDigest: try digest("33"),
            commitReceipt: try reference(
                digestByte: "44",
                role: .output,
                kind: .evidence
            ),
            inputDeclarations: inputDeclarations,
            canonicalResultLogicalID: "candidate-result",
            attestationLogicalID: "candidate-attestation",
            maximumArtifactByteCount: 1_048_576
        )
    }

    private func binding(
        logicalID: String,
        digestByte: String,
        kind: ArtifactKind
    ) throws -> FlowArtifactBinding {
        let reference = try reference(
            digestByte: digestByte,
            role: .output,
            kind: kind
        )
        return try FlowArtifactBinding(
            logicalID: logicalID,
            reference: reference,
            availability: .local(
                artifactID: reference.id,
                rootID: try ArtifactRootID(rawValue: "candidate-input-test"),
                relativePath: ArtifactRelativePath(segments: [
                    "artifacts", "\(logicalID).json",
                ])
            )
        )
    }

    private func reference(
        digestByte: String,
        role: ArtifactRole,
        kind: ArtifactKind
    ) throws -> ArtifactReference {
        try ArtifactReference(
            digest: digest(digestByte),
            byteCount: 16,
            descriptor: ArtifactDescriptor(
                role: role,
                kind: kind,
                format: .json
            )
        )
    }

    private func digest(_ byte: String) throws -> ContentDigest {
        try ContentDigest(
            algorithm: .sha256,
            hexadecimalValue: String(repeating: byte, count: 32)
        )
    }
}
