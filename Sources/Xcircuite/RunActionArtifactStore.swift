import CircuiteFoundation
import CircuiteFoundationCrypto
import CircuiteFoundationFoundation
import DesignFlowKernel
import Foundation

package struct RunActionArtifactStore: FlowArtifactPersisting {
    let store: XcircuiteWorkspaceStore
    let actionKind: String

    package init(store: XcircuiteWorkspaceStore, actionKind: String) {
        self.store = store
        self.actionKind = actionKind
    }

    package func persistArtifact(
        content: Data,
        logicalID: String,
        relativePath: ArtifactRelativePath,
        descriptor: ArtifactDescriptor,
        runID: String,
        producer: ProducerIdentity?,
        mode: FlowArtifactPersistenceMode
    ) async throws -> FlowArtifactBinding {
        _ = mode
        let digest = try SHA256ContentDigester().digest(data: content)
        let path = try contentAddressedPath(
            projectRelativePath(relativePath, runID: runID),
            digest: digest
        )
        let reference = try ArtifactReference(
            digest: digest,
            byteCount: UInt64(content.count),
            descriptor: descriptor
        )
        let binding = try FlowArtifactBinding(
            logicalID: logicalID,
            reference: reference,
            availability: .local(
                artifactID: reference.id,
                rootID: store.artifactRootID,
                relativePath: path
            ),
            producer: producer
        )
        let ledger = try await store.loadRunLedger(runID: runID)
        let actionID = "\(actionKind)-\(logicalID)-\(digest.hexadecimalValue)"
        let action: FlowRunActionRecord
        if let existing = ledger.actions.first(where: { $0.actionID == actionID }) {
            action = existing
        } else {
            let inputs = uniqueReferences(
                ledger.artifacts.map(\.reference) + ledger.actions.flatMap(\.outputs)
            ).filter { $0 != reference }
            action = FlowRunActionRecord(
                actionID: actionID,
                runID: runID,
                actor: FlowRunActor(kind: .cli, identifier: "xcircuite-flow"),
                actionKind: actionKind,
                status: .succeeded,
                inputs: inputs,
                outputs: [reference]
            )
        }
        _ = try await store.appendActionArtifact(
            content: content,
            logicalID: logicalID,
            relativePath: path,
            descriptor: descriptor,
            producer: producer,
            action: action
        )
        return binding
    }

    package func loadArtifactContent(
        for artifact: FlowArtifactBinding
    ) async throws -> Data {
        try await store.loadArtifactContent(for: artifact)
    }

    package func loadArtifactContent(
        at relativePath: ArtifactRelativePath
    ) async throws -> Data? {
        try await store.loadArtifactContent(at: relativePath)
    }

    package func artifactExists(
        at relativePath: ArtifactRelativePath
    ) async throws -> Bool {
        try await store.artifactExists(at: relativePath)
    }

    package func verifyArtifact(
        _ artifact: FlowArtifactBinding
    ) async -> ArtifactIntegrity {
        await store.verifyArtifact(artifact)
    }

    private func projectRelativePath(
        _ relativePath: ArtifactRelativePath,
        runID: String
    ) throws -> ArtifactRelativePath {
        let value = relativePath.stringValue
        let path = value.hasPrefix(".xcircuite/")
            ? value
            : ".xcircuite/\(value)"
        guard path.hasPrefix(".xcircuite/runs/\(runID)/") else {
            throw FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
                runID: runID,
                path: path
            )
        }
        return try ArtifactRelativePath(
            segments: path.split(separator: "/").map(String.init)
        )
    }

    private func contentAddressedPath(
        _ relativePath: ArtifactRelativePath,
        digest: ContentDigest
    ) throws -> ArtifactRelativePath {
        let path = relativePath.stringValue
        let pathExtension = (path as NSString).pathExtension
        let basePath = pathExtension.isEmpty
            ? path
            : String(path.dropLast(pathExtension.count + 1))
        let suffix = "-sha256-\(digest.hexadecimalValue)"
        let contentAddressed = basePath.hasSuffix(suffix)
            ? path
            : "\(basePath)\(suffix)\(pathExtension.isEmpty ? "" : ".\(pathExtension)")"
        return try ArtifactRelativePath(
            segments: contentAddressed.split(separator: "/").map(String.init)
        )
    }

    private func uniqueReferences(
        _ references: [ArtifactReference]
    ) -> [ArtifactReference] {
        var seen: Set<ArtifactReference> = []
        return references
            .sorted {
                ($0.id.description, $0.descriptor.role.rawValue)
                    < ($1.id.description, $1.descriptor.role.rawValue)
            }
            .filter { seen.insert($0).inserted }
    }
}

extension RunActionArtifactStore: FlowRunEvidencePersisting {
    package func loadArtifactEnvelopeRecords(
        runID: String
    ) async throws -> [FlowArtifactEnvelopeRecord] {
        try await store.loadArtifactEnvelopeRecords(runID: runID)
    }

    package func persistCrossArtifactEvaluation(
        _ evaluation: FlowCrossArtifactEvaluation
    ) async throws -> FlowArtifactBinding {
        try await persistJSON(
            evaluation,
            id: "cross-artifact-evaluation",
            path: ".xcircuite/runs/\(evaluation.runID)/reports/cross-artifact-evaluation.json",
            runID: evaluation.runID
        )
    }

    package func persistLoopIterationSummaries(
        _ iterations: [FlowLoopIterationSummary],
        runID: String
    ) async throws -> FlowArtifactBinding {
        try await persistJSON(
            iterations,
            id: "agent-loop-iterations",
            path: ".xcircuite/runs/\(runID)/loop/iterations.json",
            runID: runID
        )
    }

    package func persistAgentLoopSnapshot(
        _ snapshot: FlowAgentLoopSnapshot
    ) async throws -> FlowArtifactBinding {
        try await persistJSON(
            snapshot,
            id: "agent-loop-snapshot",
            path: ".xcircuite/runs/\(snapshot.runID)/loop/snapshot.json",
            runID: snapshot.runID
        )
    }

    private func persistJSON<Value: Encodable>(
        _ value: Value,
        id: String,
        path: String,
        runID: String
    ) async throws -> FlowArtifactBinding {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try await persistArtifact(
            content: encoder.encode(value),
            logicalID: id,
            relativePath: ArtifactRelativePath(
                segments: path.split(separator: "/").map(String.init)
            ),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            ),
            runID: runID,
            producer: nil,
            mode: .immutable
        )
    }
}
