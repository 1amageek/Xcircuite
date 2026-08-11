import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation

public struct XcircuiteAgentLoopLineageStore: Sendable {
    public static let directory = "lineage/agent-loop"

    private let workspaceStore: XcircuiteWorkspaceStore
    private let operationRegistry: XcircuiteOperationRegistry

    public init(
        workspaceStore: XcircuiteWorkspaceStore,
        operationRegistry: XcircuiteOperationRegistry
    ) {
        self.workspaceStore = workspaceStore
        self.operationRegistry = operationRegistry
    }

    public func persist(
        _ lineage: XcircuiteAgentLoopLineage,
        projectRoot: URL
    ) async throws -> FlowArtifactBinding {
        let canonicalRoot = projectRoot.standardizedFileURL
        guard workspaceStore.projectRoot == canonicalRoot else {
            throw XcircuiteAgentLoopLineageStoreError.projectRootMismatch(
                expected: workspaceStore.projectRoot.path(percentEncoded: false),
                actual: canonicalRoot.path(percentEncoded: false)
            )
        }
        try FlowIdentifierValidator().validate(lineage.runID, kind: .runID)
        try FlowIdentifierValidator().validate(lineage.lineageID, kind: .artifactID)
        try XcircuiteAgentLoopLineageValidator(
            operationRegistry: operationRegistry
        ).validate(lineage)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let content = try encoder.encode(lineage)
        let digest = try SHA256ContentDigester().digest(data: content)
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
        let inputs = lineage.artifacts.all.compactMap { binding in
            seenInputs.insert(binding.reference).inserted
                ? binding.reference
                : nil
        }
        var sourceLedger = try await workspaceStore.loadRunLedger(
            runID: lineage.runID
        )
        var retainedReferences = Set(sourceLedger.artifacts.map(\.reference))
        var seenMissingReferences = Set<ArtifactReference>()
        let missingBindings = lineage.artifacts.all.compactMap { binding in
            retainedReferences.contains(binding.reference)
                || !seenMissingReferences.insert(binding.reference).inserted
                ? nil
                : binding
        }
        if !missingBindings.isEmpty {
            sourceLedger = try await captureExternalInputs(
                missingBindings,
                lineageDigest: digest,
                runID: lineage.runID,
                sourceLedger: sourceLedger
            )
            retainedReferences = Set(sourceLedger.artifacts.map(\.reference))
        }
        let missingInputLogicalIDs = lineage.artifacts.all.compactMap { binding in
            retainedReferences.contains(binding.reference)
                ? nil
                : binding.logicalID
        }.sorted()
        guard missingInputLogicalIDs.isEmpty else {
            throw XcircuiteAgentLoopLineageStoreError.lineageInputsNotRetained(
                missingInputLogicalIDs
            )
        }
        let logicalID = "agent-loop-lineage-\(digest.hexadecimalValue)"
        let action = FlowRunActionRecord(
            actionID: "agent-loop-retain-lineage-\(digest.hexadecimalValue)",
            runID: lineage.runID,
            actor: FlowRunActor(
                kind: .system,
                identifier: "XcircuiteAgentLoopLineage"
            ),
            actionKind: "agentLoop.retainLineage",
            status: .succeeded,
            inputs: inputs,
            outputs: [reference],
            createdAt: sourceLedger.runManifest.finishedAt
                ?? sourceLedger.runManifest.createdAt
        )
        let relativePath = try ArtifactRelativePath(segments:
            [
                XcircuiteWorkspaceLayout.directoryName,
                "runs",
                lineage.runID,
            ]
                + Self.directory.split(separator: "/").map(String.init)
                + ["\(digest.hexadecimalValue).json"]
        )
        let ledger = try await workspaceStore.appendActionArtifact(
            content: content,
            logicalID: logicalID,
            relativePath: relativePath,
            descriptor: descriptor,
            producer: try ProducerIdentity(
                kind: .library,
                identifier: "XcircuiteAgentLoopLineage",
                version: "2"
            ),
            action: action
        )
        guard let binding = ledger.artifacts.first(where: {
            $0.logicalID == logicalID && $0.reference == reference
        }) else {
            throw XcircuiteAgentLoopLineageStoreError.persistenceFailed(
                "The agent-loop lineage action did not retain its output artifact."
            )
        }
        return binding
    }

    private func captureExternalInputs(
        _ sourceBindings: [FlowArtifactBinding],
        lineageDigest: ContentDigest,
        runID: String,
        sourceLedger: FlowRunLedger
    ) async throws -> FlowRunLedger {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var prepared: [(token: String, artifact: XcircuitePreparedArtifact)] = []
        prepared.reserveCapacity(sourceBindings.count)

        for sourceBinding in sourceBindings {
            let referenceData = try encoder.encode(sourceBinding.reference)
            let token = try SHA256ContentDigester()
                .digest(data: referenceData)
                .hexadecimalValue
            let content = try await workspaceStore.loadArtifactContent(
                for: sourceBinding
            )
            let binding = try FlowArtifactBinding(
                logicalID: "lineage-input-\(token)",
                reference: sourceBinding.reference,
                availability: .local(
                    artifactID: sourceBinding.reference.id,
                    rootID: workspaceStore.artifactRootID,
                    relativePath: ArtifactRelativePath(segments: [
                        XcircuiteWorkspaceLayout.directoryName,
                        "runs",
                        runID,
                        "lineage",
                        "inputs",
                        "\(token).artifact",
                    ])
                ),
                producer: sourceBinding.producer
            )
            prepared.append((
                token: token,
                artifact: XcircuitePreparedArtifact(
                    binding: binding,
                    content: content
                )
            ))
        }

        prepared.sort { $0.token < $1.token }
        let action = FlowRunActionRecord(
            actionID: "agent-loop-capture-inputs-\(lineageDigest.hexadecimalValue)",
            runID: runID,
            actor: FlowRunActor(
                kind: .system,
                identifier: "XcircuiteAgentLoopLineage"
            ),
            actionKind: "agentLoop.captureExternalInputs",
            status: .succeeded,
            inputs: prepared.map(\.artifact.reference),
            createdAt: sourceLedger.runManifest.finishedAt
                ?? sourceLedger.runManifest.createdAt
        )
        return try await workspaceStore.appendActionArtifacts(
            prepared.map(\.artifact),
            action: action,
            retentionRole: .capturedInputs
        )
    }
}
