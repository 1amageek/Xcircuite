import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation

/// Retains DesignFlowKernel policy output without executing database promotion.
public struct XcircuiteCandidatePromotionPolicyArtifactStore: Sendable {
    private let workspaceStore: XcircuiteWorkspaceStore
    private let digester: any ContentDigesting

    public init(
        workspaceStore: XcircuiteWorkspaceStore,
        digester: any ContentDigesting = SHA256ContentDigester()
    ) {
        self.workspaceStore = workspaceStore
        self.digester = digester
    }

    public func persist(
        decision: FlowCandidatePromotionDecision,
        authorization: FlowCandidatePromotionAuthorization,
        request: FlowCandidatePromotionRequest,
        at validationTime: Date
    ) async throws(XcircuiteCandidatePromotionPolicyArtifactStoreError)
        -> XcircuiteCandidatePromotionPolicyArtifacts {
        do {
            try FlowCandidatePromotionAuthorizationValidator().validate(
                authorization,
                decision: decision,
                request: request,
                at: validationTime
            )
        } catch {
            throw .invalidPolicyArtifact(String(describing: error))
        }

        do {
            let decisionArtifact = try await persist(
                decision,
                logicalIDPrefix: "candidate-promotion-decision",
                directory: "decisions",
                runID: decision.runID,
                producerVersion: decision.policyVersion,
                actionKind: "candidate.promotion.decision",
                inputs: [
                    request.evidenceBindingArtifact.reference,
                    request.designDiffArtifact.reference,
                ] + request.approvalArtifacts.map(\.reference),
                createdAt: decision.decidedAt
            )
            let authorizationArtifact = try await persist(
                authorization,
                logicalIDPrefix: "candidate-promotion-authorization",
                directory: "authorizations",
                runID: decision.runID,
                producerVersion: decision.policyVersion,
                actionKind: "candidate.promotion.authorization",
                inputs: [
                    decisionArtifact.reference,
                    request.evidenceBindingArtifact.reference,
                    request.designDiffArtifact.reference,
                ] + request.approvalArtifacts.map(\.reference),
                createdAt: authorization.issuedAt
            )
            return XcircuiteCandidatePromotionPolicyArtifacts(
                decision: decisionArtifact,
                authorization: authorizationArtifact
            )
        } catch {
            throw .persistenceFailed(String(describing: error))
        }
    }

    private func persist<Value: Encodable & Sendable>(
        _ value: Value,
        logicalIDPrefix: String,
        directory: String,
        runID: String,
        producerVersion: String,
        actionKind: String,
        inputs: [ArtifactReference],
        createdAt: Date
    ) async throws -> FlowArtifactBinding {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let content = try encoder.encode(value)
        let digest = try digester.digest(data: content, using: .sha256)
        let logicalID = "\(logicalIDPrefix)-\(digest.hexadecimalValue)"
        let descriptor = ArtifactDescriptor(
            role: .output,
            kind: .report,
            format: .json
        )
        let reference = try ArtifactReference(
            digest: digest,
            byteCount: UInt64(content.count),
            descriptor: descriptor
        )
        var seenInputs = Set<ArtifactReference>()
        let action = FlowRunActionRecord(
            actionID: "\(logicalIDPrefix)-\(digest.hexadecimalValue)",
            runID: runID,
            actor: FlowRunActor(
                kind: .system,
                identifier: "DesignFlowKernel"
            ),
            actionKind: actionKind,
            status: .succeeded,
            inputs: inputs.filter { seenInputs.insert($0).inserted },
            outputs: [reference],
            createdAt: createdAt
        )
        let ledger = try await workspaceStore.appendActionArtifact(
            content: content,
            logicalID: logicalID,
            relativePath: try ArtifactRelativePath(segments: [
                XcircuiteWorkspaceLayout.directoryName,
                "runs",
                runID,
                "review",
                "promotion-policy",
                directory,
                "\(digest.hexadecimalValue).json",
            ]),
            descriptor: descriptor,
            producer: try ProducerIdentity(
                kind: .library,
                identifier: "DesignFlowKernel",
                version: producerVersion
            ),
            action: action
        )
        guard let binding = ledger.artifacts.first(where: {
            $0.logicalID == logicalID && $0.reference == reference
        }) else {
            throw XcircuiteCandidatePromotionPolicyArtifactStoreError
                .persistenceFailed(
                    "The promotion policy action did not retain its output artifact."
                )
        }
        return binding
    }
}
