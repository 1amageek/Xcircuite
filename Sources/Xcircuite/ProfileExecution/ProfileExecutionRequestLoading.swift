import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation
import PDKCore
import PDKProfileAdmission
import PDKSourceCapture

struct ProfileExecutionRequestLoading {
    static let maximumRequestBytes: UInt64 = 16 * 1024 * 1024

    func load<Value: Decodable>(_ type: Value.Type, input: XcircuiteFlowInputReference,
                               context: FlowExecutionContext) async throws -> (Value, FlowArtifactBinding, Data) {
        try await context.checkCancellation()
        let root = try context.xcircuiteProjectRoot()
        let resources = try Self.resources()
        defer { resources.close() }
        let budget = try Self.accessBudget()
        let rootID = try ArtifactRootID(rawValue: "xcircuite-project")
        let source: FlowArtifactBinding
        let capture: CapturedPDKSource
        switch input {
        case .path, .stageRawArtifact:
            let url = try await input.resolveExisting(projectRoot: root, runDirectory: context.xcircuiteRunDirectory(), infrastructure: context.infrastructure)
            let path = try ProjectPathBoundary().relativePath(for: url, projectRoot: root)
            let relative = try ArtifactRelativePath(segments: path.split(separator: "/").map(String.init))
            capture = try await LocalPDKBoundedSourceCapturer().discover(descriptor: .init(role: .input, kind: .request, format: .json),
                rootURL: root, rootID: rootID, relativePath: relative, budget: budget, resources: resources)
            source = try .init(logicalID: "profile-source-request", reference: capture.reference,
                availability: .local(artifactID: capture.reference.id, rootID: rootID, relativePath: relative))
        case .artifact(let binding):
            source = binding
            capture = try await Self.capture(binding, root: root, budget: budget, resources: resources)
        case .stageArtifact(let selector):
            source = try await input.resolveStageArtifactReference(selector, projectRoot: root,
                runDirectory: context.xcircuiteRunDirectory(), infrastructure: context.infrastructure,
                boundedRead: { binding in
                    let capture = try await Self.capture(binding, root: root, budget: budget, resources: resources)
                    return capture.withBytes { $0.withUnsafeBufferPointer { Data(buffer: $0) } }
                })
            capture = try await Self.capture(source, root: root, budget: budget, resources: resources)
        }
        guard source.kind == .request, source.format == .json else { throw ProfileExecutionError.invalidRequest("request descriptor") }
        let reservation = try resources.reserve(.init(dimension: .temporaryBytes, amount: max(1, capture.byteCount)))
        let data = capture.withBytes { $0.withUnsafeBufferPointer { Data(buffer: $0) } }
        let value = try JSONDecoder().decode(type, from: data)
        withExtendedLifetime(reservation) {}
        return (value, source, data)
    }
    private static func capture(_ binding: FlowArtifactBinding, root: URL, budget: ArtifactAccessBudget,
                                resources: LocalPDKAdmissionResources) async throws -> CapturedPDKSource {
        guard binding.reference.byteCount <= maximumRequestBytes else { throw ProfileExecutionError.invalidRequest("request byte ceiling") }
        let path = try binding.requireLocalRelativePath()
        return try await LocalPDKBoundedSourceCapturer().capture(reference: binding.reference, rootURL: root,
            rootID: ArtifactRootID(rawValue: "xcircuite-project"), relativePath: path, budget: budget, resources: resources)
    }
    private static func accessBudget() throws -> ArtifactAccessBudget {
        try .init(maximumPageByteCount: 4096, maximumTotalByteCount: maximumRequestBytes, maximumPageCount: maximumRequestBytes / 4096 + 1,
            maximumWorkUnitCount: maximumRequestBytes * 64, maximumDurationNanoseconds: 30000000000)
    }
    private static func resources() throws -> LocalPDKAdmissionResources {
        .init(budget: try .init(limits: Dictionary(uniqueKeysWithValues: PDKAdmissionResourceDimension.allCases.map {
            ($0, maximumRequestBytes * 64) }), maximumElapsedNanoseconds: 30000000000))
    }
    func retain(_ source: FlowArtifactBinding, data: Data, stageID: String, context: FlowExecutionContext) async throws -> FlowArtifactBinding {
        let retained = try await context.persistArtifact(data, artifactID: "profile-request", stageID: stageID,
            fileName: "profile-request.json", role: source.role, kind: source.kind, format: source.format,
            producer: source.producer, mode: .immutable)
        guard retained.reference == source.reference else { throw ProfileExecutionError.outputMismatch("retained request") }
        return retained
    }
    func record(stage: FlowStageResult, store: XcircuiteWorkspaceStore) async throws -> ProfileExecutionRecord {
        guard let binding = stage.artifacts.first(where: { $0.logicalID == "profile-execution-record" }) else {
            throw ProfileExecutionError.resumeMismatch("missing execution record")
        }
        let record = try JSONDecoder().decode(ProfileExecutionRecord.self, from: await store.verifiedData(for: binding))
        guard record.schemaVersion == 1, record.completed, record.stageID == stage.stageID,
              record.preparation.schemaVersion == 1,
              record.claim.scopedClaim.domainEvidenceReference == record.preparationReference else {
            throw ProfileExecutionError.resumeMismatch("record schema/completion/evidence")
        }
        for reference in [record.requestReference, record.preparationReference, record.claimReference, record.resultReference] {
            guard stage.artifacts.contains(where: { $0.reference == reference }) else { throw ProfileExecutionError.resumeMismatch("record artifact binding") }
        }
        let preparation = try JSONDecoder().decode(ProfilePreparationObservation.self,
            from: await store.verifiedData(for: stage.artifacts.first { $0.reference == record.preparationReference }!))
        let claim = try JSONDecoder().decode(PDKExecutionConsumptionClaim.self,
            from: await store.verifiedData(for: stage.artifacts.first { $0.reference == record.claimReference }!))
        guard preparation == record.preparation, claim == record.claim else { throw ProfileExecutionError.resumeMismatch("record preparation/claim") }
        return record
    }
}
