import DesignFlowKernel
import CircuiteFoundation
import Foundation
import LVSEngine
import Testing
import ToolQualification
@testable import Xcircuite

@Suite("LVS summary envelope builder")
struct LVSSummaryEnvelopeBuilderTests {
    @Test func duplicateMismatchBucketsProduceUniqueFeedbackChannels() async throws {
        let root = try makeTemporaryRoot("duplicate-lvs-buckets")
        defer { removeTemporaryRoot(root) }
        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: root)
        try await workspaceStore.ensureWorkspace()
        let runID = "run-lvs-envelope"
        let runDirectory = try await prepareTestRun(runID: runID, store: workspaceStore)
        let manifest = try await workspaceStore.loadManifest()
        let rawDirectory = runDirectory
            .appending(path: "stages")
            .appending(path: "008-lvs")
            .appending(path: "raw")
        try FileManager.default.createDirectory(at: rawDirectory, withIntermediateDirectories: true)

        let bucket = LVSMismatchBucketSummary(
            ruleID: "LVS_MODEL_MISMATCH",
            category: "model",
            componentSignature: "M",
            parameterName: nil,
            layoutModel: "nmos",
            schematicModel: "pmos",
            activeCount: 1,
            waivedCount: 0,
            layoutCount: nil,
            schematicCount: nil,
            layoutPorts: [],
            schematicPorts: [],
            suggestedFixes: ["repair-layout-or-schematic-mapping"]
        )
        let summary = LVSRunSummaryReport(
            reportURL: nil,
            manifestURL: nil,
            summary: LVSRunSummary(
                executionStatus: .completed,
                verdict: .mismatch,
                readiness: .ready,
                blockingReasons: [],
                backendID: "native",
                toolName: "SyntheticLVS",
                topCell: "TOP",
                layoutInputKind: "layout-netlist",
                diagnosticSummary: LVSDiagnosticSummary(infoCount: 0, warningCount: 0, errorCount: 2),
                activeMismatchCount: 2,
                waivedMismatchCount: 0,
                mismatchBuckets: [bucket, bucket],
                extractedLayoutNetlistURL: nil,
                unusedWaiverIDs: []
            )
        )
        let summaryURL = rawDirectory.appending(path: "lvs-summary.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(summary).write(to: summaryURL, options: .atomic)
        let dependencyURL = rawDirectory.appending(path: "lvs-correspondence.json")
        try Data("{}".utf8).write(to: dependencyURL, options: .atomic)
        let producer = try ProducerIdentity(
            kind: .engine,
            identifier: "lvsengine-native",
            version: LVSExecutionProvenance.nativeImplementationVersion,
            build: LVSExecutionProvenance.currentExecutableDigest()
        )
        let artifactBuilder = StageArtifactReferenceBuilder()
        let summaryBinding = try artifactBuilder.reference(
            for: summaryURL,
            projectRoot: root,
            artifactID: "lvs-summary",
            kind: .report,
            format: .json,
            producer: producer
        )
        let dependencyBinding = try artifactBuilder.reference(
            for: dependencyURL,
            projectRoot: root,
            artifactID: "lvs-correspondence",
            kind: .report,
            format: .json,
            producer: producer
        )

        let envelopeReference = try await LVSSummaryEnvelopeBuilder().envelopeReference(
            summary: summary,
            summaryArtifactID: "lvs-summary",
            stageArtifacts: [summaryBinding, dependencyBinding],
            gateStatus: .failed,
            diagnostics: [],
            stageID: "008-lvs",
            toolID: "native-lvs",
            producer: producer,
            context: FlowExecutionContext(
                workspaceID: try FlowWorkspaceID(rawValue: manifest.identity.projectID),
                runID: runID,
                infrastructure: workspaceStore,
                toolRegistry: ToolRegistry(),
                healthResults: [:]
            )
        )

        let envelope = try JSONDecoder().decode(
            FlowArtifactEnvelope.self,
            from: Data(contentsOf: root.appending(path: envelopeReference.path))
        )
        #expect(envelope.binding == summaryBinding)
        #expect(envelope.reference == summaryBinding.reference)
        #expect(envelope.dependencies == [
            FlowArtifactDependency(
                artifactID: dependencyBinding.artifactID,
                path: dependencyBinding.path,
                role: dependencyBinding.artifactID,
                required: true
            ),
        ])
        #expect(envelopeReference.producer == producer)
        let feedbackSignals = try #require(envelope.evaluationResult?.feedbackSignals)
        let repairSignals = feedbackSignals.filter { $0.signalID.hasSuffix("-repair-feedback") }

        #expect(repairSignals.count == 2)
        #expect(Set(repairSignals.map { $0.signalID }).count == 2)
        #expect(Set(repairSignals.compactMap { $0.channelID }).count == 2)
        #expect(repairSignals.contains { $0.channelID == "lvs-mismatch-0-lvs-model-mismatch-active-count" })
        #expect(repairSignals.contains { $0.channelID == "lvs-mismatch-1-lvs-model-mismatch-active-count" })
    }

    private func makeTemporaryRoot(_ name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "LVSSummaryEnvelopeBuilderTests-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func removeTemporaryRoot(_ root: URL) {
        let path = root.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else {
            return
        }

        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove temporary root: \(error)")
        }
    }
}
