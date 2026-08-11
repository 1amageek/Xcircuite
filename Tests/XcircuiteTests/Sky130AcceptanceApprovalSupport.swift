import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation
@testable import Xcircuite

enum Sky130AcceptanceApprovalSupport {
    enum PersistenceError: Error, Equatable {
        case approvalArtifactNotRetained(String)
        case approvalInputsNotRetained([String])
    }

    static func persist(
        _ approval: FlowApprovalRecord,
        commitExecutionArtifact: FlowArtifactBinding,
        reviewedStageArtifact: FlowArtifactBinding,
        designDiffArtifact: FlowArtifactBinding,
        using store: XcircuiteWorkspaceStore
    ) async throws -> FlowArtifactBinding {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let content = try encoder.encode(approval)
        let descriptor = ArtifactDescriptor(
            role: .output,
            kind: .report,
            format: .json
        )
        let reference = try ArtifactReference(
            digest: try SHA256ContentDigester().digest(data: content),
            byteCount: UInt64(content.count),
            descriptor: descriptor
        )
        let logicalID = "approval-\(approval.stageID)"
        let relativePath = try ArtifactRelativePath(segments: [
            ".xcircuite",
            "runs",
            approval.runID,
            "approvals",
            "\(approval.stageID).json",
        ])
        let action = FlowRunActionRecord(
            actionID: "approval-\(approval.stageID)-\(reference.digest.hexadecimalValue)",
            runID: approval.runID,
            stageID: approval.stageID,
            actor: FlowRunActor(
                kind: approval.reviewerKind,
                identifier: approval.reviewer
            ),
            actionKind: FlowRunReviewDecisionKind.approval.rawValue,
            status: .succeeded,
            inputs: [
                commitExecutionArtifact.reference,
                reviewedStageArtifact.reference,
                designDiffArtifact.reference,
            ],
            outputs: [reference],
            context: FlowRunActionContext(
                reviewDecision: FlowRunActionContext.ReviewDecision(
                    kind: .approval,
                    decision: approval.verdict.rawValue,
                    targetID: approval.stageID,
                    targetPath: relativePath.stringValue,
                    reason: approval.note
                )
            ),
            createdAt: approval.createdAt
        )
        let ledgerBeforeApproval = try await store.loadRunLedger(
            runID: approval.runID
        )
        let retainedReferences = Set(
            ledgerBeforeApproval.artifacts.map(\.reference)
        )
        let namedInputs = [
            ("commitExecution", commitExecutionArtifact.reference),
            ("reviewedStage", reviewedStageArtifact.reference),
            ("designDiff", designDiffArtifact.reference),
        ]
        let missingInputs = namedInputs.compactMap { name, reference in
            retainedReferences.contains(reference) ? nil : name
        }
        guard missingInputs.isEmpty else {
            throw PersistenceError.approvalInputsNotRetained(missingInputs)
        }
        let ledger = try await store.appendApprovalArtifact(
            content: content,
            logicalID: logicalID,
            relativePath: relativePath,
            descriptor: descriptor,
            producer: ProducerIdentity(
                kind: .tool,
                identifier: "circuit-studio-review",
                version: "1"
            ),
            approval: approval,
            action: action
        )
        guard let artifact = ledger.artifacts.first(where: {
            $0.logicalID == logicalID && $0.reference == reference
        }) else {
            throw PersistenceError.approvalArtifactNotRetained(approval.stageID)
        }
        return artifact
    }

    static func persistSignoffBundle(
        _ content: Data,
        logicalID: String,
        runID: String,
        inputArtifacts: [FlowArtifactBinding],
        createdAt: Date,
        using store: XcircuiteWorkspaceStore
    ) async throws -> FlowArtifactBinding {
        let descriptor = ArtifactDescriptor(
            role: .output,
            kind: .release,
            format: .json
        )
        let reference = try ArtifactReference(
            digest: SHA256ContentDigester().digest(data: content),
            byteCount: UInt64(content.count),
            descriptor: descriptor
        )
        let relativePath = try ArtifactRelativePath(segments: [
            ".xcircuite", "runs", runID, "release", "signoff-bundle.json",
        ])
        let producer = try ProducerIdentity(
            kind: .engine,
            identifier: "release-signoff",
            version: "1"
        )
        let binding = try FlowArtifactBinding(
            logicalID: logicalID,
            reference: reference,
            availability: .local(
                artifactID: reference.id,
                rootID: store.artifactRootID,
                relativePath: relativePath
            ),
            producer: producer
        )
        let action = FlowRunActionRecord(
            actionID: "release-signoff-\(reference.digest.hexadecimalValue)",
            runID: runID,
            stageID: "release.signoff",
            actor: FlowRunActor(kind: .system, identifier: "release-engine"),
            actionKind: "release.signoff",
            status: .succeeded,
            inputs: inputArtifacts.map(\.reference),
            outputs: [reference],
            createdAt: createdAt
        )
        let ledger = try await store.appendActionArtifact(
            content: content,
            logicalID: logicalID,
            relativePath: relativePath,
            descriptor: descriptor,
            producer: producer,
            action: action
        )
        guard let retained = ledger.artifacts.first(where: { $0 == binding }) else {
            throw PersistenceError.approvalArtifactNotRetained(logicalID)
        }
        return retained
    }
}
