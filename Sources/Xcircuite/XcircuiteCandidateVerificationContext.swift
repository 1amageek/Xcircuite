import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation

public struct XcircuiteCandidateVerificationContext: Sendable, Hashable, Codable {
    public static let currentSchemaVersion = 2
    public static let maximumEncodedByteCount: UInt64 = 1_048_576

    public let schemaVersion: Int
    public let runID: String
    public let stageID: String
    public let evidenceType: String
    public let candidateRevision: DesignRevisionReference
    public let semanticGraphDigest: ContentDigest
    public let commitReceipt: ArtifactReference
    public let inputDeclarations: [
        XcircuiteCandidateVerificationInputDeclaration
    ]
    public let canonicalResultLogicalID: String
    public let attestationLogicalID: String
    public let maximumArtifactByteCount: UInt64

    public init(
        runID: String,
        stageID: String,
        evidenceType: String,
        candidateRevision: DesignRevisionReference,
        semanticGraphDigest: ContentDigest,
        commitReceipt: ArtifactReference,
        inputDeclarations: [XcircuiteCandidateVerificationInputDeclaration],
        canonicalResultLogicalID: String,
        attestationLogicalID: String,
        maximumArtifactByteCount: UInt64
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.runID = runID
        self.stageID = stageID
        self.evidenceType = evidenceType
        self.candidateRevision = candidateRevision
        self.semanticGraphDigest = semanticGraphDigest
        self.commitReceipt = commitReceipt
        self.inputDeclarations = inputDeclarations
        self.canonicalResultLogicalID = canonicalResultLogicalID
        self.attestationLogicalID = attestationLogicalID
        self.maximumArtifactByteCount = maximumArtifactByteCount
    }

    public static func logicalID(for stageID: String) throws -> String {
        try stageScopedLogicalID(
            prefix: "candidate-verification-context",
            stageID: stageID
        )
    }

    public static func consumptionLogicalID(for stageID: String) throws -> String {
        try stageScopedLogicalID(
            prefix: "candidate-input-consumption",
            stageID: stageID
        )
    }

    private static func stageScopedLogicalID(
        prefix: String,
        stageID: String
    ) throws -> String {
        try FlowIdentifierValidator().validate(stageID, kind: .stageID)
        let readable = "\(prefix)-\(stageID)"
        if readable.count <= 128 {
            return readable
        }
        let digest = try SHA256ContentDigester().digest(
            data: Data(stageID.utf8)
        )
        return "\(prefix)-\(digest.hexadecimalValue)"
    }
}
