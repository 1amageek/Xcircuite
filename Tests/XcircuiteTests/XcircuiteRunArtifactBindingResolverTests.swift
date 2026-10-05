import CircuiteFoundation
import DesignFlowKernel
import Foundation
import Testing
@testable import Xcircuite

@Suite("Run artifact binding resolver")
struct XcircuiteRunArtifactBindingResolverTests {
    @Test("exact reference resolution coalesces logical aliases at one availability")
    func logicalAliasesResolveOneAvailability() async throws {
        let root = try makeTemporaryRoot("run-binding-alias")
        defer { removeTemporaryRoot(root) }
        let runID = "run-binding-alias"
        let store = try await prepareStore(root: root, runID: runID)
        let original = try writeProjectBinding(Data("profile".utf8), path: "inputs/profile.json", logicalID: "deck", root: root)
        let alias = try FlowArtifactBinding(logicalID: "corner", reference: original.reference, availability: original.availability, producer: original.producer)
        let view = try FlowArtifactBinding(logicalID: "view",
            reference: .init(id: original.reference.id, descriptor: .init(role: .input, kind: .technology, format: .json)),
            availability: original.availability, producer: original.producer)
        try await registerPlan(runID: runID, inputs: [original, alias, view], store: store)
        let resolved = try await XcircuiteRunArtifactBindingResolver().resolve(
            references: [original.reference, view.reference], runID: runID, infrastructure: store)
        #expect(resolved == [alias, view])
    }

    @Test("one availability with conflicting producer does not resolve implicitly")
    func conflictingAliasProducerIsRejected() async throws {
        let root = try makeTemporaryRoot("run-binding-producer-alias")
        defer { removeTemporaryRoot(root) }
        let runID = "run-binding-producer-alias"
        let store = try await prepareStore(root: root, runID: runID)
        let original = try writeProjectBinding(Data("profile".utf8), path: "inputs/profile.json", logicalID: "deck", root: root)
        let alias = try FlowArtifactBinding(logicalID: "view", reference: original.reference, availability: original.availability,
            producer: .init(kind: .engine, identifier: "different", version: "1"))
        try await registerPlan(runID: runID, inputs: [original, alias], store: store)
        await #expect(throws: XcircuiteRunArtifactBindingResolutionError.availabilityBindingCount(artifactID: original.reference.id, count: 2)) {
            _ = try await XcircuiteRunArtifactBindingResolver().resolve(
                references: [original.reference], runID: runID, infrastructure: store)
        }
    }

    @Test("planned stage inputs resolve in request order")
    func plannedInputsResolveInRequestOrder() async throws {
        let root = try makeTemporaryRoot("run-binding-resolver-order")
        defer { removeTemporaryRoot(root) }
        let runID = "run-binding-resolver-order"
        let store = try await prepareStore(root: root, runID: runID)
        let first = try writeProjectBinding(
            Data("first".utf8),
            path: "inputs/first.json",
            logicalID: "first-input",
            root: root
        )
        let second = try writeProjectBinding(
            Data("second".utf8),
            path: "inputs/second.json",
            logicalID: "second-input",
            root: root
        )
        try await registerPlan(
            runID: runID,
            inputs: [first, second],
            store: store
        )

        let resolved = try await XcircuiteRunArtifactBindingResolver().resolve(
            references: [second.reference, first.reference],
            runID: runID,
            infrastructure: store
        )

        #expect(resolved == [second, first])
    }

    @Test("multiple availability bindings for one content identity are rejected")
    func ambiguousAvailabilityIsRejected() async throws {
        let root = try makeTemporaryRoot("run-binding-resolver-ambiguous")
        defer { removeTemporaryRoot(root) }
        let runID = "run-binding-resolver-ambiguous"
        let store = try await prepareStore(root: root, runID: runID)
        let content = Data("same-content".utf8)
        let planned = try writeProjectBinding(
            content,
            path: "inputs/planned.json",
            logicalID: "planned-input",
            root: root
        )
        let retained = try await store.persistArtifact(
            content: content,
            logicalID: "retained-input",
            relativePath: try ArtifactRelativePath(segments: [
                ".xcircuite", "runs", runID, "inputs", "retained.json",
            ]),
            descriptor: planned.descriptor,
            runID: runID,
            producer: nil,
            mode: .immutable
        )
        #expect(planned.reference == retained.reference)
        #expect(planned.availability != retained.availability)
        try await registerPlan(
            runID: runID,
            inputs: [planned],
            store: store
        )

        do {
            _ = try await XcircuiteRunArtifactBindingResolver().resolve(
                references: [planned.reference],
                runID: runID,
                infrastructure: store
            )
            Issue.record("Ambiguous availability must not be selected implicitly.")
        } catch let error as XcircuiteRunArtifactBindingResolutionError {
            guard case .availabilityBindingCount(let artifactID, let count) = error else {
                Issue.record("Expected availability binding count failure, received \(error).")
                return
            }
            #expect(artifactID == planned.reference.id)
            #expect(count == 2)
        }
    }

    @Test("retained stage results expose exact output bindings")
    func retainedStageResultExposesOutputs() async throws {
        let root = try makeTemporaryRoot("run-binding-resolver-stage-output")
        defer { removeTemporaryRoot(root) }
        let runID = "run-binding-resolver-stage-output"
        let store = try await prepareStore(root: root, runID: runID)
        let output = try writeProjectBinding(
            Data("stage-output".utf8),
            path: ".xcircuite/runs/\(runID)/stages/producer/raw/output.json",
            logicalID: "producer-output",
            root: root,
            role: .output
        )
        let stageResult = FlowStageResult(
            stageID: "producer",
            status: .succeeded,
            artifacts: [output]
        )
        _ = try await persistTestStageResult(
            stageResult,
            runID: runID,
            store: store
        )

        let resolved = try await XcircuiteRunArtifactBindingResolver().resolve(
            references: [output.reference],
            runID: runID,
            infrastructure: store
        )

        #expect(resolved == [output])
    }

    @Test("tampered planned input fails exact integrity verification")
    func tamperedPlannedInputIsRejected() async throws {
        let root = try makeTemporaryRoot("run-binding-resolver-tamper")
        defer { removeTemporaryRoot(root) }
        let runID = "run-binding-resolver-tamper"
        let store = try await prepareStore(root: root, runID: runID)
        let binding = try writeProjectBinding(
            Data("expected".utf8),
            path: "inputs/tampered.json",
            logicalID: "tampered-input",
            root: root
        )
        try await registerPlan(
            runID: runID,
            inputs: [binding],
            store: store
        )
        try Data("tampered".utf8).write(
            to: root.appending(path: binding.path),
            options: .atomic
        )

        do {
            _ = try await XcircuiteRunArtifactBindingResolver().resolve(
                references: [binding.reference],
                runID: runID,
                infrastructure: store
            )
            Issue.record("Tampered content must not resolve successfully.")
        } catch let error as XcircuiteRunArtifactBindingResolutionError {
            guard case .integrityFailed(let artifactID, let issueCodes) = error else {
                Issue.record("Expected integrity failure, received \(error).")
                return
            }
            #expect(artifactID == binding.reference.id)
            #expect(issueCodes.contains("digestMismatch"))
        }
    }

    private func prepareStore(
        root: URL,
        runID: String
    ) async throws -> XcircuiteWorkspaceStore {
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        try await prepareTestRun(runID: runID, store: store)
        return store
    }

    private func registerPlan(
        runID: String,
        inputs: [FlowArtifactBinding],
        store: XcircuiteWorkspaceStore
    ) async throws {
        _ = try await FlowRunLedgerCoordinator(persistence: store).update(
            runID: runID
        ) { ledger in
            ledger.plan = FlowRunPlan(
                runID: runID,
                intent: "Resolve exact stage inputs",
                stages: [FlowStageDefinition(
                    stageID: "resolve-inputs",
                    displayName: "Resolve inputs"
                )],
                stageInputs: [FlowStageInputBinding(
                    stageID: "resolve-inputs",
                    artifacts: inputs
                )]
            )
        }
    }

    private func writeProjectBinding(
        _ content: Data,
        path: String,
        logicalID: String,
        root: URL,
        role: ArtifactRole = .input
    ) throws -> FlowArtifactBinding {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try content.write(to: url, options: .atomic)
        return try StageArtifactReferenceBuilder().reference(
            for: url,
            projectRoot: root,
            artifactID: logicalID,
            role: role,
            kind: .other,
            format: .json
        )
    }

    private func makeTemporaryRoot(_ name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "\(name)-\(UUID().uuidString)"
        )
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        return root
    }

    private func removeTemporaryRoot(_ root: URL) {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove temporary root: \(error)")
        }
    }
}
