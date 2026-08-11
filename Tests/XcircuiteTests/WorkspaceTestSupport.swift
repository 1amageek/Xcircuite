import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation
@testable import Xcircuite

@discardableResult
func prepareTestRun(
    runID: String,
    store: XcircuiteWorkspaceStore
) async throws -> URL {
    let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
    let manifest = try FlowRunManifest(
        runID: runID,
        status: .created,
        actor: FlowRunActor(kind: .system, identifier: "test"),
        createdAt: timestamp,
        updatedAt: timestamp
    )
    let ledger = FlowRunLedger(
        runID: runID,
        runManifest: manifest,
        stages: []
    )
    try await store.saveRunLedger(ledger)
    return try await store.runWorkspaceURL(runID: runID)
}

func finalizeTestRun(
    runID: String,
    stageResults: [FlowStageResult],
    store: XcircuiteWorkspaceStore
) async throws {
    var ledger = try await store.loadRunLedger(runID: runID)
    let startedAt = max(
        ledger.runManifest.createdAt,
        ledger.runManifest.updatedAt
    )
    ledger.runManifest = try FlowRunManifest(
        runID: runID,
        status: .running,
        revision: ledger.runManifest.revision + 1,
        actor: ledger.runManifest.actor,
        intent: ledger.runManifest.intent,
        parentRunID: ledger.runManifest.parentRunID,
        createdAt: ledger.runManifest.createdAt,
        updatedAt: startedAt,
        startedAt: startedAt,
        artifacts: ledger.artifacts
    )
    ledger.stages = stageResults
    ledger = try await store.saveRunLedger(ledger)

    let finishedAt = startedAt.addingTimeInterval(1)
    let provenance = try ExecutionProvenance(
        producer: ProducerIdentity(
            kind: .library,
            identifier: "XcircuiteTests",
            version: "1"
        ),
        startedAt: ExecutionTimestamp(
            secondsSinceUnixEpoch: startedAt.timeIntervalSince1970
        ),
        completedAt: ExecutionTimestamp(
            secondsSinceUnixEpoch: finishedAt.timeIntervalSince1970
        )
    )
    ledger.evidence = try EvidenceManifest.contentAddressed(
        provenance: provenance,
        artifacts: ledger.artifacts.map(\.reference),
        digester: SHA256ContentDigester()
    )
    ledger.runManifest = try FlowRunManifest(
        runID: runID,
        status: .succeeded,
        revision: ledger.runManifest.revision + 1,
        actor: ledger.runManifest.actor,
        intent: ledger.runManifest.intent,
        parentRunID: ledger.runManifest.parentRunID,
        createdAt: ledger.runManifest.createdAt,
        updatedAt: finishedAt,
        startedAt: startedAt,
        finishedAt: finishedAt,
        artifacts: ledger.artifacts
    )
    _ = try await store.saveRunLedger(ledger)
}

@discardableResult
func persistTestStageResult(
    _ result: FlowStageResult,
    runID: String,
    store: XcircuiteWorkspaceStore
) async throws -> FlowArtifactBinding {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let content = try encoder.encode(result)
    return try await store.persistRunControlArtifact(
        content: content,
        logicalID: "\(result.stageID)-result",
        relativePath: try ArtifactRelativePath(segments: [
            ".xcircuite",
            "runs",
            runID,
            "stages",
            result.stageID,
            "result.json",
        ]),
        descriptor: ArtifactDescriptor(
            role: .output,
            kind: .other,
            format: .json
        ),
        runID: runID,
        mode: .replaceable
    )
}

@discardableResult
func retainTestArtifact(
    _ binding: FlowArtifactBinding,
    runID: String,
    store: XcircuiteWorkspaceStore,
    projectRoot: URL
) async throws -> FlowArtifactBinding {
    guard projectRoot.standardizedFileURL == store.projectRoot else {
        throw XcircuiteWorkspaceStoreError.invalidArtifactLocation(
            binding.availabilityDescription
        )
    }
    let content = try await store.loadArtifactContent(for: binding)
    return try await store.persistArtifact(
        content: content,
        logicalID: binding.logicalID,
        relativePath: binding.requireLocalRelativePath(),
        descriptor: binding.descriptor,
        runID: runID,
        producer: binding.producer,
        mode: .replaceable
    )
}

@discardableResult
func retainTestProjectInput(
    path: String,
    artifactID: String,
    kind: ArtifactKind,
    format: ArtifactFormat,
    runID: String,
    store: XcircuiteWorkspaceStore,
    projectRoot: URL
) async throws -> FlowArtifactBinding {
    let reference = try StageArtifactReferenceBuilder().reference(
        for: projectRoot.appending(path: path),
        projectRoot: projectRoot,
        artifactID: artifactID,
        role: .input,
        kind: kind,
        format: format
    )
    return try await retainTestArtifact(
        reference,
        runID: runID,
        store: store,
        projectRoot: projectRoot
    )
}

func retainLVSInputs(
    layoutPath: String,
    schematicPath: String,
    runID: String,
    store: XcircuiteWorkspaceStore,
    root: URL
) async throws {
    _ = try await retainTestProjectInput(
        path: layoutPath,
        artifactID: "\(runID)-layout-netlist-input",
        kind: .netlist,
        format: .spice,
        runID: runID,
        store: store,
        projectRoot: root
    )
    _ = try await retainTestProjectInput(
        path: schematicPath,
        artifactID: "\(runID)-schematic-netlist-input",
        kind: .netlist,
        format: .spice,
        runID: runID,
        store: store,
        projectRoot: root
    )
}

@discardableResult
func persistTestArtifactEnvelope(
    _ envelope: FlowArtifactEnvelope,
    runID: String,
    store: XcircuiteWorkspaceStore
) async throws -> FlowArtifactBinding {
    try FlowArtifactEnvelopeValidator().validate(envelope)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try await store.persistArtifact(
        content: encoder.encode(envelope),
        logicalID: envelope.artifactID,
        relativePath: try ArtifactRelativePath(segments: [
            ".xcircuite",
            "runs",
            runID,
            "evidence",
            "\(envelope.artifactID)-envelope.json",
        ]),
        descriptor: ArtifactDescriptor(
            role: .output,
            kind: .report,
            format: .json
        ),
        runID: runID,
        producer: envelope.producer?.identity ?? envelope.binding.producer,
        mode: .replaceable
    )
}
