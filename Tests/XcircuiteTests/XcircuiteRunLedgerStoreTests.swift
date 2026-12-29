import Foundation
import CryptoKit
import DesignFlowKernel
import CircuiteFoundation
import Testing
@testable import Xcircuite

@Suite("Xcircuite run-ledger persistence")
struct XcircuiteRunLedgerPersistenceTests {
    @Test(arguments: ["unchanged", "removed", "descriptor"])
    func preservesImmutableAliasesDuringLedgerUpdates(change: String) async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let runID = "run-immutable-aliases"
        let original = try makeRetainedArtifactBinding(path: "aliased-profile.json", store: store)
        let view = try FlowArtifactBinding(logicalID: "profile-view",
            reference: .init(id: original.reference.id, descriptor: .init(role: .input, kind: .technology, format: .json)),
            availability: original.availability, producer: original.producer)
        var initial = try makeLedger(runID: runID)
        initial.artifacts = [original, view]
        initial.runManifest = try manifest(from: initial.runManifest, artifacts: initial.artifacts)
        _ = try await store.saveRunLedger(initial)
        var proposed = try await store.loadRunLedger(runID: runID)
        let corner = try FlowArtifactBinding(logicalID: "profile-corner", reference: original.reference,
            availability: original.availability, producer: original.producer)
        proposed.artifacts.append(corner)
        if change == "removed" { proposed.artifacts.removeAll { $0.logicalID == view.logicalID } }
        if change == "descriptor" {
            proposed.artifacts.removeAll { $0.logicalID == view.logicalID }
            proposed.artifacts.append(try .init(logicalID: view.logicalID, reference: original.reference,
                availability: view.availability, producer: view.producer))
        }
        proposed.runManifest = try manifest(from: proposed.runManifest, artifacts: proposed.artifacts,
            revision: proposed.runManifest.revision + 1)
        if change == "unchanged" {
            let saved = try await store.saveRunLedger(proposed)
            #expect(Set(saved.artifacts) == Set([original, view, corner]))
            #expect(try await store.loadRunLedger(runID: runID) == saved)
            let originalBytes = try await store.verifiedData(for: original)
            let viewBytes = try await store.verifiedData(for: view)
            #expect(try await store.verifiedData(for: original.reference) == originalBytes)
            #expect(try await store.verifiedData(for: view.reference) == viewBytes)
        } else {
            await #expect(throws: FlowRunLedgerPersistenceError.artifactReferenceMutation(runID: runID, path: view.path)) {
                _ = try await store.saveRunLedger(proposed)
            }
            #expect(Set(try await store.loadRunLedger(runID: runID).artifacts) == Set(initial.artifacts))
        }
    }

    @Test
    func rejectsUnsafeRunIDsBeforeTouchingDisk() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        await #expect(throws: FlowIdentifierValidationError.invalidIdentifier(
            kind: FlowIdentifierKind.runID.rawValue,
            value: "../escape"
        )) {
            _ = try await store.loadRunLedger(runID: "../escape")
        }
    }

    @Test
    func persistsLifecycleThroughKernelCoordinator() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.saveRunLedger(try makeLedger(runID: "run-1"))

        let transitioned = try await FlowRunLedgerCoordinator(persistence: store).transition(
            runID: "run-1",
            to: .running
        )
        #expect(transitioned.runManifest.status == .running)
        #expect(transitioned.runManifest.revision == 1)

        let reloaded = try await store.loadRunLedger(runID: "run-1")
        #expect(reloaded == transitioned)

        let projectManifest = try await store.loadManifest()
        #expect(projectManifest.runs == [
            FlowRunReference(
                runID: "run-1",
                manifestPath: ".xcircuite/runs/run-1/manifest.json"
            )
        ])
    }

    @Test
    func canonicalizesPersistedEvidenceArtifactOrder() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let bindings = try ["z-report.json", "a-report.json"].map {
            try makeRetainedArtifactBinding(path: $0, store: store)
        }
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var ledger = try makeLedger(runID: "run-evidence-order")
        ledger.artifacts = bindings
        ledger.runManifest = try FlowRunManifest(
            runID: ledger.runID,
            status: .created,
            actor: ledger.runManifest.actor,
            createdAt: now,
            updatedAt: now,
            artifacts: bindings
        )
        let provenance = try ExecutionProvenance(
            producer: ProducerIdentity(kind: .engine, identifier: "test-engine", version: "1"),
            inputs: bindings.map(\.reference),
            startedAt: now,
            completedAt: now
        )
        ledger.evidence = EvidenceManifest(
            id: EvidenceManifestID(high: 1, low: 1),
            provenance: provenance,
            artifacts: bindings.map(\.reference)
        )

        try await store.saveRunLedger(ledger)
        let persisted = try await store.loadRunLedger(runID: ledger.runID)

        #expect(persisted.artifacts.map(\.path) == bindings.map(\.path).sorted())
        #expect(persisted.evidence?.artifacts == persisted.artifacts.map(\.reference))
        #expect(
            persisted.evidence?.provenance.inputs
                == bindings.map(\.reference).sorted(by: artifactReferenceOrder)
        )
    }

    @Test
    func rejectsNonProjectionEvidenceInventoryChanges() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let bindings = try ["first.json", "unattested.json"].map {
            try makeRetainedArtifactBinding(path: $0, store: store)
        }
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var ledger = try makeLedger(runID: "run-evidence-mismatch")
        ledger.artifacts = bindings
        ledger.runManifest = try FlowRunManifest(
            runID: ledger.runID,
            status: .created,
            actor: ledger.runManifest.actor,
            createdAt: now,
            updatedAt: now,
            artifacts: bindings
        )
        let provenance = try ExecutionProvenance(
            producer: ProducerIdentity(kind: .engine, identifier: "test-engine", version: "1"),
            inputs: [bindings[0].reference],
            startedAt: now,
            completedAt: now
        )
        ledger.evidence = EvidenceManifest(
            id: EvidenceManifestID(high: 1, low: 2),
            provenance: provenance,
            artifacts: [bindings[0].reference]
        )

        await #expect(throws: FlowRunLedgerPersistenceError.invalidEvidenceProjection(
            runID: ledger.runID,
            issue: .evidenceArtifactInventoryMismatch
        )) {
            try await store.saveRunLedger(ledger)
        }
    }

    @Test
    func concurrentRunCreationRetainsEveryProjectManifestReference() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let first = try XcircuiteWorkspaceStore(projectRoot: root)
        let second = try XcircuiteWorkspaceStore(projectRoot: root)

        async let firstSave: FlowRunLedger = first.saveRunLedger(try makeLedger(runID: "run-a"))
        async let secondSave: FlowRunLedger = second.saveRunLedger(try makeLedger(runID: "run-b"))
        _ = try await (firstSave, secondSave)

        let projectManifest = try await first.loadManifest()
        #expect(projectManifest.runs.map(\.runID) == ["run-a", "run-b"])
    }

    @Test
    func persistingDesignDiffUpdatesCanonicalLedgerField() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.saveRunLedger(try makeLedger(runID: "run-diff"))
        let diff = DesignDiff(
            runID: "run-diff",
            title: "Layout repair",
            actor: "test",
            changes: [
                DesignDiffChange(
                    changeID: "change-1",
                    domain: .layout,
                    operation: .replace,
                    path: "layout/top.gds",
                    summary: "Replace repaired layout"
                )
            ]
        )

        let reference = try await store.persistDesignDiff(diff)
        let ledger = try await store.loadRunLedger(runID: "run-diff")

        #expect(ledger.designDiff == diff)
        #expect(ledger.artifacts.contains(reference))
        #expect(ledger.runManifest.revision == 1)
    }

    @Test
    func directLedgerSaveRejectsRetainedArtifactProducerMutation() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let runID = "run-artifact-lineage"
        let unbound = try makeRetainedArtifactBinding(
            path: "retained-result.json",
            store: store
        )
        let originalProducer = try ProducerIdentity(
            kind: .engine,
            identifier: "timing-sta",
            version: "1.0.0"
        )
        let retained = try FlowArtifactBinding(
            logicalID: unbound.logicalID,
            reference: unbound.reference,
            availability: unbound.availability,
            producer: originalProducer
        )
        var initial = try makeLedger(runID: runID)
        initial.artifacts = [retained]
        initial.runManifest = try manifest(from: initial.runManifest, artifacts: [retained])
        _ = try await store.saveRunLedger(initial)

        let replacement = try FlowArtifactBinding(
            logicalID: retained.logicalID,
            reference: retained.reference,
            availability: retained.availability,
            producer: try ProducerIdentity(
                kind: .engine,
                identifier: "different-engine",
                version: "9.0.0"
            )
        )
        var proposal = try await store.loadRunLedger(runID: runID)
        proposal.artifacts = [replacement]
        proposal.runManifest = try manifest(
            from: proposal.runManifest,
            artifacts: [replacement],
            revision: proposal.runManifest.revision + 1
        )

        await #expect(throws: FlowRunLedgerPersistenceError.artifactReferenceMutation(
            runID: runID,
            path: replacement.path
        )) {
            _ = try await store.saveRunLedger(proposal)
        }
    }

    @Test
    func isolatesLedgersByBoundProjectRoot() async throws {
        let root = try makeTemporaryRoot()
        let otherRoot = try makeTemporaryRoot()
        defer {
            remove(root)
            remove(otherRoot)
        }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let otherStore = try XcircuiteWorkspaceStore(projectRoot: otherRoot)
        try await store.saveRunLedger(try makeLedger(runID: "run-1"))

        await #expect(throws: FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: "run-1")) {
            _ = try await otherStore.loadRunLedger(runID: "run-1")
        }

        #expect(try await store.loadRunLedger(runID: "run-1").runID == "run-1")
    }

    @Test
    func rejectsStaleConcurrentWriter() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let first = try XcircuiteWorkspaceStore(projectRoot: root)
        let second = try XcircuiteWorkspaceStore(projectRoot: root)
        let initial = try makeLedger(runID: "run-1")
        try await first.saveRunLedger(initial)

        _ = try await FlowRunLedgerCoordinator(persistence: first).transition(
            runID: "run-1",
            to: .running
        )
        var stale = try makeLedger(runID: "run-1", revision: 1)
        stale.progressEvents.append(
            FlowRunProgressEvent(
                runID: "run-1",
                sequence: 1,
                kind: .runStarted,
                runStatus: .running,
                message: "stale"
            )
        )

        await #expect(throws: FlowRunLedgerPersistenceError.concurrentUpdate(
            runID: "run-1",
            expectedRevision: 2,
            actualRevision: 1
        )) {
            try await second.saveRunLedger(stale)
        }
    }

    @Test
    func atomicRevisionCheckAllowsExactlyOneConcurrentWriter() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let first = try XcircuiteWorkspaceStore(projectRoot: root)
        let second = try XcircuiteWorkspaceStore(projectRoot: root)
        try await first.saveRunLedger(try makeLedger(runID: "run-cas"))

        var firstProposal = try makeLedger(runID: "run-cas", revision: 1)
        firstProposal.progressEvents.append(progressEvent(runID: "run-cas", sequence: 1))
        var secondProposal = try makeLedger(runID: "run-cas", revision: 1)
        secondProposal.progressEvents.append(progressEvent(runID: "run-cas", sequence: 2))
        let firstLedger = firstProposal
        let secondLedger = secondProposal

        async let firstResult = capture {
            try await first.saveRunLedger(firstLedger)
        }
        async let secondResult = capture {
            try await second.saveRunLedger(secondLedger)
        }
        let results = await [firstResult, secondResult]
        #expect(results.filter(\.isSuccess).count == 1)
        #expect(results.filter(\.isConcurrentUpdate).count == 1)
    }

    @Test
    func concurrentProgressAppendsPersistEveryEventWithUniqueSequence() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let firstStore = try XcircuiteWorkspaceStore(projectRoot: root)
        let secondStore = try XcircuiteWorkspaceStore(projectRoot: root)
        try await firstStore.saveRunLedger(try makeLedger(runID: "run-progress"))
        let firstProgress = FlowRunProgressStore(persistence: firstStore)
        let secondProgress = FlowRunProgressStore(persistence: secondStore)

        async let first = firstProgress.appendEvent(
            runID: "run-progress",
            kind: .runStarted,
            runStatus: .running,
            message: "first writer"
        )
        async let second = secondProgress.appendEvent(
            runID: "run-progress",
            kind: .runStarted,
            runStatus: .running,
            message: "second writer"
        )
        let events = try await [first, second]

        #expect(Set(events.map(\.sequence)) == [1, 2])
        let persistedEvents = try await firstProgress.loadProgressEvents(runID: "run-progress")
        #expect(persistedEvents.count == 2)
        #expect(persistedEvents.map(\.sequence) == [1, 2])
        #expect(Set(persistedEvents.map(\.message)) == ["first writer", "second writer"])
        let ledger = try await firstStore.loadRunLedger(runID: "run-progress")
        #expect(ledger.progressEvents == persistedEvents)
    }

    @Test
    func revalidatesRetainedArtifactsOnLoad() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let workspace = try XcircuiteWorkspaceStore(projectRoot: root)
        let path = ".xcircuite/runs/run-1/report.json"
        try await workspace.writeImmutable(Data("qualified".utf8), to: path)
        let binding = try makeArtifactBinding(
            logicalID: "retained-report",
            path: path,
            content: Data("qualified".utf8),
            rootID: workspace.artifactRootID,
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            )
        )
        var ledger = try makeLedger(runID: "run-1")
        ledger.artifacts = [binding]
        ledger.runManifest = try manifest(
            from: ledger.runManifest,
            artifacts: [binding]
        )
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.saveRunLedger(ledger)

        try await workspace.write(Data("tampered".utf8), to: path)
        let reviewLedger = try await store.loadRunLedgerForReview(runID: "run-1")
        #expect(reviewLedger.artifacts == [binding])
        do {
            _ = try await store.loadAttestedRunLedger(runID: "run-1")
            Issue.record("Expected retained artifact integrity failure.")
        } catch let error as FlowRunLedgerPersistenceError {
            guard case .artifactIntegrityFailure(let failedPath, _) = error else {
                Issue.record("Unexpected ledger error: \(error.localizedDescription)")
                return
            }
            #expect(failedPath == path)
        }
    }

    @Test
    func recoversInterruptedRunLedgerGenerationBeforeReading() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.saveRunLedger(try makeLedger(runID: "run-recovery"))
        let interruptedStore = try XcircuiteWorkspaceStore(
            projectRoot: root,
            transactionFault: .afterOperation(0)
        )
        let proposal = try makeLedger(runID: "run-recovery", revision: 1)

        await #expect(throws: XcircuiteWorkspaceTransactionError.injectedFailure(.afterOperation(0))) {
            try await interruptedStore.saveRunLedger(proposal)
        }

        let recovered = try await store.loadRunLedger(runID: "run-recovery")
        #expect(recovered == proposal)
        let transactionDirectory = root.appending(path: ".xcircuite/transactions")
        let remaining = try FileManager.default.contentsOfDirectory(
            at: transactionDirectory,
            includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "json" }
        #expect(remaining.isEmpty)
    }

    @Test
    func rejectsDifferentEmbeddedRunIdentifier() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.saveRunLedger(try makeLedger(runID: "run-identity"))
        var corrupted = try await store.loadRunLedger(runID: "run-identity")
        corrupted.runManifest = try FlowRunManifest(
            runID: "different-run",
            status: .created,
            revision: 0,
            actor: FlowRunActor(kind: .system, identifier: "test"),
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        try writeRawLedger(corrupted, root: root)

        await #expect(throws: FlowRunLedgerPersistenceError.runIdentifierMismatch(
            requested: "run-identity",
            stored: "different-run"
        )) {
            _ = try await store.loadRunLedger(runID: "run-identity")
        }
    }

    @Test
    func rejectsDifferentCanonicalAndEmbeddedManifests() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.saveRunLedger(try makeLedger(runID: "run-manifest"))
        let differentManifest = try FlowRunManifest(
            runID: "run-manifest",
            status: .running,
            revision: 1,
            actor: FlowRunActor(kind: .system, identifier: "test"),
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            startedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let manifestURL = root.appending(path: ".xcircuite/runs/run-manifest/manifest.json")
        try sortedEncoder().encode(differentManifest).write(to: manifestURL, options: .atomic)

        do {
            _ = try await store.loadRunLedger(runID: "run-manifest")
            Issue.record("Expected canonical manifest mismatch.")
        } catch let error as FlowRunLedgerPersistenceError {
            guard case .decodingFailed(let message) = error else {
                Issue.record("Unexpected ledger error: \(error.localizedDescription)")
                return
            }
            #expect(message.contains("Canonical and embedded run manifests differ"))
        }
    }

    @Test
    func rejectsDifferentLedgerAndManifestArtifactSets() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.saveRunLedger(try makeLedger(runID: "run-artifacts"))
        let artifactPath = ".xcircuite/runs/run-artifacts/report.json"
        let artifactData = Data("retained".utf8)
        try artifactData.write(to: root.appending(path: artifactPath), options: .atomic)
        let binding = try makeArtifactBinding(
            logicalID: "retained-report",
            path: artifactPath,
            content: artifactData,
            rootID: store.artifactRootID,
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            )
        )
        var corrupted = try await store.loadRunLedger(runID: "run-artifacts")
        corrupted.artifacts = [binding]
        try writeRawLedger(corrupted, root: root)

        do {
            _ = try await store.loadRunLedger(runID: "run-artifacts")
            Issue.record("Expected artifact-set mismatch.")
        } catch let error as FlowRunLedgerPersistenceError {
            guard case .decodingFailed(let message) = error else {
                Issue.record("Unexpected ledger error: \(error.localizedDescription)")
                return
            }
            #expect(message.contains("different artifact sets"))
        }
    }

    @Test
    func appendsActionArtifactWithoutMutatingAnalysisEvidenceInventory() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.saveRunLedger(try makeLedger(runID: "run-action"))
        let content = Data("retained review".utf8)
        let binding = try makeActionArtifactBinding(
            runID: "run-action",
            name: "review/retained.json",
            content: content,
            rootID: store.artifactRootID
        )
        let action = makeAction(
            actionID: "retain-review",
            runID: "run-action",
            output: binding.reference
        )

        let updated = try await appendActionArtifact(
            content: content,
            binding: binding,
            action: action,
            using: store
        )

        #expect(updated.actions == [action])
        #expect(updated.artifacts == [binding])
        #expect(updated.runManifest.artifacts == [binding])
        #expect(try binding.requireLocalRootID() == store.artifactRootID)
        #expect(
            try binding.requireLocalRelativePath().stringValue
                == ".xcircuite/runs/run-action/review/retained.json"
        )
        #expect(updated.evidence == nil)
        #expect(updated.runManifest.revision == 1)
        #expect(try await store.loadArtifactContent(for: binding) == content)
        #expect(
            try await store.read(from: ".xcircuite/runs/run-action/actions.jsonl")
                == sortedEncoder().encode(action) + Data([0x0A])
        )
    }

    @Test
    func appendsMultipleActionArtifactsAndProjectEditAtomically() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let runID = "run-batch-action"
        try await store.saveRunLedger(try makeLedger(runID: runID))
        let originalDesign = Data("{\"enabled\":true}".utf8)
        let updatedDesign = Data("{\"enabled\":false}".utf8)
        let designPath = "design/waivers.json"
        try FileManager.default.createDirectory(
            at: root.appending(path: "design"),
            withIntermediateDirectories: true
        )
        try originalDesign.write(to: root.appending(path: designPath), options: .atomic)

        let beforeContent = Data("before".utf8)
        let afterContent = Data("after".utf8)
        let beforeBinding = try makeActionArtifactBinding(
            runID: runID,
            name: "review/edit/before.json",
            content: beforeContent,
            rootID: store.artifactRootID
        )
        let afterBinding = try makeActionArtifactBinding(
            runID: runID,
            name: "review/edit/after.json",
            content: afterContent,
            rootID: store.artifactRootID
        )
        let action = FlowRunActionRecord(
            actionID: "apply-edit",
            runID: runID,
            actor: FlowRunActor(kind: .human, identifier: "reviewer"),
            actionKind: "review.applyEdit",
            status: .succeeded,
            outputs: [beforeBinding.reference, afterBinding.reference],
            createdAt: Date(timeIntervalSince1970: 1_700_000_001)
        )

        let updated = try await store.appendActionArtifacts(
            [
                XcircuitePreparedArtifact(
                    binding: beforeBinding,
                    content: beforeContent
                ),
                XcircuitePreparedArtifact(
                    binding: afterBinding,
                    content: afterContent
                ),
            ],
            action: action,
            replacingProjectArtifactAt: designPath,
            expectedContent: originalDesign,
            replacementContent: updatedDesign
        )

        #expect(updated.actions == [action])
        #expect(Set(updated.artifacts) == Set([beforeBinding, afterBinding]))
        #expect(Set(updated.runManifest.artifacts) == Set([beforeBinding, afterBinding]))
        #expect(try Data(contentsOf: root.appending(path: designPath)) == updatedDesign)
        #expect(try await store.loadArtifactContent(for: beforeBinding) == beforeContent)
        #expect(try await store.loadArtifactContent(for: afterBinding) == afterContent)
    }

    @Test
    func capturedInputRetentionRejectsArtifactMissingFromActionInputs() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let runID = "run-captured-input-membership"
        try await store.saveRunLedger(try makeLedger(runID: runID))
        let content = Data("external lineage input".utf8)
        let path = ".xcircuite/runs/\(runID)/lineage/inputs/source.artifact"
        let binding = try makeArtifactBinding(
            logicalID: "external-lineage-input",
            path: path,
            content: content,
            rootID: store.artifactRootID,
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .report,
                format: .json
            )
        )
        let action = FlowRunActionRecord(
            actionID: "capture-external-input",
            runID: runID,
            actor: FlowRunActor(kind: .system, identifier: "test"),
            actionKind: "agentLoop.captureExternalInputs",
            status: .succeeded,
            outputs: [binding.reference],
            createdAt: Date(timeIntervalSince1970: 1_700_000_001)
        )

        await #expect(throws: FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
            runID: runID,
            path: path
        )) {
            _ = try await store.appendActionArtifacts(
                [XcircuitePreparedArtifact(binding: binding, content: content)],
                action: action,
                retentionRole: .capturedInputs
            )
        }

        let unchanged = try await store.loadRunLedger(runID: runID)
        #expect(unchanged.actions.isEmpty)
        #expect(unchanged.artifacts.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: path).path()))
    }

    @Test
    func producedOutputRetentionRejectsInputRoleArtifact() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let runID = "run-produced-output-role"
        try await store.saveRunLedger(try makeLedger(runID: runID))
        let content = Data("must remain an input".utf8)
        let path = ".xcircuite/runs/\(runID)/actions/input.json"
        let binding = try makeArtifactBinding(
            logicalID: "input-role-artifact",
            path: path,
            content: content,
            rootID: store.artifactRootID,
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .report,
                format: .json
            )
        )
        let action = FlowRunActionRecord(
            actionID: "produce-input-role-artifact",
            runID: runID,
            actor: FlowRunActor(kind: .system, identifier: "test"),
            actionKind: "test.produce",
            status: .succeeded,
            outputs: [binding.reference],
            createdAt: Date(timeIntervalSince1970: 1_700_000_001)
        )

        await #expect(throws: FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
            runID: runID,
            path: path
        )) {
            _ = try await store.appendActionArtifacts(
                [XcircuitePreparedArtifact(binding: binding, content: content)],
                action: action
            )
        }

        let unchanged = try await store.loadRunLedger(runID: runID)
        #expect(unchanged.actions.isEmpty)
        #expect(unchanged.artifacts.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: path).path()))
    }

    @Test
    func identicalActionAppendIsIdempotentAndConflictingDuplicateIsRejected() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.saveRunLedger(try makeLedger(runID: "run-duplicate"))
        let content = Data("first".utf8)
        let binding = try makeActionArtifactBinding(
            runID: "run-duplicate",
            name: "review/decision.json",
            content: content,
            rootID: store.artifactRootID
        )
        let action = makeAction(
            actionID: "decision-1",
            runID: "run-duplicate",
            output: binding.reference
        )
        let first = try await appendActionArtifact(
            content: content,
            binding: binding,
            action: action,
            using: store
        )
        let repeated = try await appendActionArtifact(
            content: content,
            binding: binding,
            action: action,
            using: store
        )
        #expect(repeated == first)

        let conflictingContent = Data("second".utf8)
        let conflictingBinding = try makeActionArtifactBinding(
            runID: "run-duplicate",
            name: "review/second-decision.json",
            content: conflictingContent,
            rootID: store.artifactRootID
        )
        let conflictingAction = makeAction(
            actionID: action.actionID,
            runID: "run-duplicate",
            output: conflictingBinding.reference
        )
        await #expect(throws: FlowRunLedgerPersistenceError.duplicateActionID(
            runID: "run-duplicate",
            actionID: action.actionID
        )) {
            _ = try await appendActionArtifact(
                content: conflictingContent,
                binding: conflictingBinding,
                action: conflictingAction,
                using: store
            )
        }
        #expect(!FileManager.default.fileExists(
            atPath: root.appending(path: conflictingBinding.path).path(percentEncoded: false)
        ))
    }

    @Test
    func directLedgerSaveRejectsRetainedActionMutation() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.saveRunLedger(try makeLedger(runID: "run-action-ledger-mutation"))
        let content = Data("trusted action".utf8)
        let binding = try makeActionArtifactBinding(
            runID: "run-action-ledger-mutation",
            name: "review/action.json",
            content: content,
            rootID: store.artifactRootID
        )
        _ = try await appendActionArtifact(
            content: content,
            binding: binding,
            action: makeAction(
                actionID: "trusted-action",
                runID: "run-action-ledger-mutation",
                output: binding.reference
            ),
            using: store
        )

        var proposed = try await store.loadRunLedger(runID: "run-action-ledger-mutation")
        proposed.actions = [
            FlowRunActionRecord(
                actionID: "trusted-action",
                runID: proposed.runID,
                actor: FlowRunActor(kind: .system, identifier: "test"),
                actionKind: "review.mutated",
                status: .succeeded,
                outputs: [binding.reference],
                createdAt: Date(timeIntervalSince1970: 1_700_000_001)
            ),
        ]
        proposed.runManifest = try FlowRunManifest(
            runID: proposed.runManifest.runID,
            status: proposed.runManifest.status,
            revision: proposed.runManifest.revision + 1,
            actor: proposed.runManifest.actor,
            intent: proposed.runManifest.intent,
            parentRunID: proposed.runManifest.parentRunID,
            createdAt: proposed.runManifest.createdAt,
            updatedAt: proposed.runManifest.updatedAt.addingTimeInterval(1),
            startedAt: proposed.runManifest.startedAt,
            finishedAt: proposed.runManifest.finishedAt,
            artifacts: proposed.runManifest.artifacts
        )

        await #expect(throws: FlowRunLedgerPersistenceError.protectedProjectionMutation(
            runID: proposed.runID,
            field: "actions"
        )) {
            _ = try await store.saveRunLedger(proposed)
        }
    }

    @Test
    func directLedgerSaveRejectsUnretainedActionOutputWithoutPoisoningTheRun() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let runID = "run-unretained-action-output"
        let missingContent = Data("missing".utf8)
        let missingBinding = try makeActionArtifactBinding(
            runID: runID,
            name: "review/missing.json",
            content: missingContent,
            rootID: store.artifactRootID
        )
        var poisoned = try makeLedger(runID: runID)
        poisoned.actions = [makeAction(
            actionID: "bind-missing-output",
            runID: runID,
            output: missingBinding.reference
        )]

        await #expect(throws: FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
            runID: runID,
            path: missingBinding.reference.id.description
        )) {
            _ = try await store.saveRunLedger(poisoned)
        }

        await #expect(throws: FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: runID)) {
            _ = try await store.loadRunLedger(runID: runID)
        }
    }

    @Test
    func approvalAppendRejectsNoncanonicalPayloadWithoutChangingLedger() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let inputs = try ["plan.json", "verification.json"].map {
            try makeRetainedArtifactBinding(path: $0, store: store)
        }
        var initial = try makeLedger(runID: "run-approval")
        initial.artifacts = inputs
        initial.runManifest = try manifest(
            from: initial.runManifest,
            artifacts: inputs
        )
        try await store.saveRunLedger(initial)
        let approval = FlowApprovalRecord(
            runID: "run-approval",
            stageID: "risk-approval",
            verdict: .approved,
            reviewer: "reviewer",
            reviewerKind: .human,
            createdAt: Date(timeIntervalSince1970: 1_700_000_001),
            evidence: FlowApprovalEvidenceBinding(plan: inputs[0], stageResult: inputs[1])
        )
        let invalidContent = Data("not the encoded approval".utf8)
        let approvalBinding = try makeApprovalArtifactBinding(
            approval: approval,
            content: invalidContent,
            rootID: store.artifactRootID
        )
        let action = FlowRunActionRecord(
            actionID: "approve-risk",
            runID: approval.runID,
            stageID: approval.stageID,
            actor: FlowRunActor(kind: .human, identifier: "reviewer"),
            actionKind: "review.approve",
            status: .succeeded,
            inputs: inputs.map(\.reference),
            outputs: [approvalBinding.reference],
            createdAt: approval.createdAt
        )

        await #expect(throws: FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
            runID: approval.runID,
            path: approvalBinding.path
        )) {
            _ = try await appendApprovalArtifact(
                content: invalidContent,
                binding: approvalBinding,
                approval: approval,
                action: action,
                using: store
            )
        }

        let unchanged = try await store.loadRunLedger(runID: approval.runID)
        #expect(unchanged.runManifest.revision == 0)
        #expect(unchanged.actions.isEmpty)
        #expect(unchanged.approvals.isEmpty)
        #expect(!FileManager.default.fileExists(
            atPath: root.appending(path: approvalBinding.path).path(percentEncoded: false)
        ))
    }

    @Test
    func terminalApprovalAppendRefreshesEvidenceWithoutReopeningLifecycle() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let runID = "run-terminal-approval"
        let retainedInputs = try ["plan.json", "verification.json"].map {
            try makeRetainedArtifactBinding(path: $0, store: store)
        }
        let completedAt = Date(timeIntervalSince1970: 1_700_000_010)
        let terminal = try await finalizeSuccessfulRun(
            runID: runID,
            retainedArtifacts: retainedInputs,
            completedAt: completedAt,
            store: store
        )
        let approval = FlowApprovalRecord(
            runID: runID,
            stageID: "candidate-promotion-review",
            verdict: .approved,
            reviewer: "reviewer",
            reviewerKind: .human,
            createdAt: completedAt.addingTimeInterval(1),
            evidence: FlowApprovalEvidenceBinding(
                plan: retainedInputs[0],
                stageResult: retainedInputs[1]
            )
        )
        let encoder = sortedEncoder()
        let content = try encoder.encode(approval)
        let binding = try makeApprovalArtifactBinding(
            approval: approval,
            content: content,
            rootID: store.artifactRootID
        )
        let action = FlowRunActionRecord(
            actionID: "approve-terminal-candidate",
            runID: runID,
            stageID: approval.stageID,
            actor: FlowRunActor(kind: .human, identifier: approval.reviewer),
            actionKind: FlowRunReviewDecisionKind.approval.rawValue,
            status: .succeeded,
            inputs: retainedInputs.map(\.reference),
            outputs: [binding.reference],
            createdAt: approval.createdAt
        )

        let updated = try await appendApprovalArtifact(
            content: content,
            binding: binding,
            approval: approval,
            action: action,
            using: store
        )

        #expect(updated.runManifest.status == .succeeded)
        #expect(updated.runManifest.revision == terminal.runManifest.revision + 1)
        #expect(updated.runManifest.startedAt == terminal.runManifest.startedAt)
        #expect(updated.runManifest.finishedAt == terminal.runManifest.finishedAt)
        #expect(updated.approvals == [approval])
        #expect(updated.actions == [action])
        #expect(Set(updated.artifacts) == Set(retainedInputs + [binding]))
        #expect(updated.evidence?.artifacts == updated.artifacts.map(\.reference))
        #expect(updated.evidence?.id != terminal.evidence?.id)
        #expect(try await store.loadAttestedRunLedger(runID: runID) == updated)
    }

    @Test
    func terminalBatchActionAppendRefreshesEvidenceWithoutReopeningLifecycle() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let runID = "run-terminal-action-batch"
        let retainedInputs = try ["terminal-input.json"].map {
            try makeRetainedArtifactBinding(path: $0, store: store)
        }
        let terminal = try await finalizeSuccessfulRun(
            runID: runID,
            retainedArtifacts: retainedInputs,
            completedAt: Date(timeIntervalSince1970: 1_700_000_010),
            store: store
        )
        let content = Data("terminal review summary".utf8)
        let binding = try makeActionArtifactBinding(
            runID: runID,
            name: "review/terminal-summary.json",
            content: content,
            rootID: store.artifactRootID
        )
        let action = FlowRunActionRecord(
            actionID: "retain-terminal-review-summary",
            runID: runID,
            actor: FlowRunActor(kind: .human, identifier: "reviewer"),
            actionKind: "review.retainSummary",
            status: .succeeded,
            inputs: retainedInputs.map(\.reference),
            outputs: [binding.reference],
            createdAt: Date(timeIntervalSince1970: 1_700_000_011)
        )

        let staleRevision = terminal.runManifest.revision - 1
        let conflict = FlowRunLedgerPersistenceError.concurrentUpdate(
            runID: runID, expectedRevision: staleRevision, actualRevision: terminal.runManifest.revision
        )
        await #expect(throws: conflict) {
            _ = try await store.appendActionArtifacts(
                [XcircuitePreparedArtifact(binding: binding, content: content)],
                action: action,
                expectedRevision: staleRevision
            )
        }
        let unchanged = try await store.loadAttestedRunLedger(runID: runID)
        #expect(unchanged == terminal)
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: binding.path).path))

        let updated = try await store.appendActionArtifacts(
            [XcircuitePreparedArtifact(binding: binding, content: content)],
            action: action
        )

        #expect(updated.runManifest.status == .succeeded)
        #expect(updated.runManifest.revision == terminal.runManifest.revision + 1)
        #expect(updated.runManifest.startedAt == terminal.runManifest.startedAt)
        #expect(updated.runManifest.finishedAt == terminal.runManifest.finishedAt)
        #expect(updated.actions == [action])
        #expect(Set(updated.artifacts) == Set(retainedInputs + [binding]))
        #expect(updated.evidence?.artifacts == updated.artifacts.map(\.reference))
        #expect(updated.evidence?.id != terminal.evidence?.id)
        #expect(try await store.loadAttestedRunLedger(runID: runID) == updated)
    }

    @Test
    func interruptedActionAppendRollsForwardAsOneLedgerGeneration() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.saveRunLedger(try makeLedger(runID: "run-recover-action"))
        let interruptedStore = try XcircuiteWorkspaceStore(
            projectRoot: root,
            transactionFault: .afterOperation(0)
        )
        let content = Data("recoverable action".utf8)
        let binding = try makeActionArtifactBinding(
            runID: "run-recover-action",
            name: "review/recoverable.json",
            content: content,
            rootID: store.artifactRootID
        )
        let action = makeAction(
            actionID: "recover-action",
            runID: "run-recover-action",
            output: binding.reference
        )

        await #expect(throws: XcircuiteWorkspaceTransactionError.injectedFailure(.afterOperation(0))) {
            _ = try await appendActionArtifact(
                content: content,
                binding: binding,
                action: action,
                using: interruptedStore
            )
        }

        let recovered = try await store.loadRunLedger(runID: "run-recover-action")
        #expect(recovered.actions == [action])
        #expect(recovered.runManifest.revision == 1)
        #expect(recovered.artifacts == [binding])
        #expect(try await store.loadArtifactContent(for: binding) == content)
        #expect(try await store.read(from: ".xcircuite/runs/run-recover-action/actions.jsonl").isEmpty == false)
    }

    @Test
    func actionAppendRejectsTamperedRetainedActionArtifactBeforeCommit() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.saveRunLedger(try makeLedger(runID: "run-action-tamper"))
        let firstContent = Data("trusted".utf8)
        let firstBinding = try makeActionArtifactBinding(
            runID: "run-action-tamper",
            name: "review/first.json",
            content: firstContent,
            rootID: store.artifactRootID
        )
        _ = try await appendActionArtifact(
            content: firstContent,
            binding: firstBinding,
            action: makeAction(
                actionID: "first-action",
                runID: "run-action-tamper",
                output: firstBinding.reference
            ),
            using: store
        )
        try Data("tampered".utf8).write(
            to: root.appending(path: firstBinding.path),
            options: .atomic
        )
        let secondContent = Data("must not commit".utf8)
        let secondBinding = try makeActionArtifactBinding(
            runID: "run-action-tamper",
            name: "review/second.json",
            content: secondContent,
            rootID: store.artifactRootID
        )

        do {
            _ = try await appendActionArtifact(
                content: secondContent,
                binding: secondBinding,
                action: makeAction(
                    actionID: "second-action",
                    runID: "run-action-tamper",
                    output: secondBinding.reference
                ),
                using: store
            )
            Issue.record("Expected retained action artifact integrity failure.")
        } catch let error as FlowRunLedgerPersistenceError {
            guard case .artifactIntegrityFailure(let path, _) = error else {
                Issue.record("Unexpected persistence error: \(error.localizedDescription)")
                return
            }
            #expect(path == firstBinding.path)
        }
        #expect(!FileManager.default.fileExists(
            atPath: root.appending(path: secondBinding.path).path(percentEncoded: false)
        ))
    }

    @Test
    func atomicActionAppendDoesNotCreateDirectoryForMissingRun() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let runID = "missing-run"

        await #expect(throws: FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: runID)) {
            try await store.appendRunAction(
                FlowRunActionRecord(
                    actionID: "missing-run-action",
                    runID: runID,
                    actor: FlowRunActor(kind: .system, identifier: "test"),
                    actionKind: "review.inspect",
                    status: .succeeded
                )
            )
        }

        #expect(!FileManager.default.fileExists(
            atPath: root.appending(path: ".xcircuite/runs/\(runID)").path(percentEncoded: false)
        ))
    }

    @Test
    func auditedProjectArtifactMutationCommitsSourceAndActionTogether() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let runID = "audited-project-mutation"
        try await store.saveRunLedger(try makeLedger(runID: runID))
        let before = Data("before".utf8)
        let after = Data("after".utf8)
        try FileManager.default.createDirectory(
            at: root.appending(path: "design"),
            withIntermediateDirectories: true
        )
        try before.write(to: root.appending(path: "design/config.json"), options: .atomic)
        let action = FlowRunActionRecord(
            actionID: "replace-config",
            runID: runID,
            actor: FlowRunActor(kind: .human, identifier: "reviewer"),
            actionKind: "review.replaceProjectArtifact",
            status: .succeeded
        )

        let updated = try await store.appendRunAction(
            action,
            replacingProjectArtifactAt: "design/config.json",
            expectedContent: before,
            replacementContent: after
        )

        #expect(try Data(contentsOf: root.appending(path: "design/config.json")) == after)
        #expect(updated.actions == [action])
        #expect(try await store.loadRunLedger(runID: runID).actions == [action])
    }

    @Test
    func auditedProjectArtifactMutationRejectsStaleExpectedContentWithoutAppending() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let runID = "stale-project-mutation"
        try await store.saveRunLedger(try makeLedger(runID: runID))
        let current = Data("current".utf8)
        try FileManager.default.createDirectory(
            at: root.appending(path: "design"),
            withIntermediateDirectories: true
        )
        try current.write(to: root.appending(path: "design/config.json"), options: .atomic)

        await #expect(throws: XcircuiteWorkspaceStoreError.projectArtifactChanged("design/config.json")) {
            _ = try await store.appendRunAction(
                FlowRunActionRecord(
                    actionID: "stale-replace",
                    runID: runID,
                    actor: FlowRunActor(kind: .human, identifier: "reviewer"),
                    actionKind: "review.replaceProjectArtifact",
                    status: .succeeded
                ),
                replacingProjectArtifactAt: "design/config.json",
                expectedContent: Data("stale".utf8),
                replacementContent: Data("replacement".utf8)
            )
        }
        #expect(try Data(contentsOf: root.appending(path: "design/config.json")) == current)
        #expect(try await store.loadRunLedger(runID: runID).actions.isEmpty)
    }

    @Test
    func atomicActionAppendRejectsTamperedActionProjection() async throws {
        let root = try makeTemporaryRoot()
        defer { remove(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let runID = "run-tampered-action-projection"
        try await store.saveRunLedger(try makeLedger(runID: runID))
        try await store.appendRunAction(
            FlowRunActionRecord(
                actionID: "first-action",
                runID: runID,
                actor: FlowRunActor(kind: .system, identifier: "test"),
                actionKind: "review.inspect",
                status: .succeeded,
                createdAt: Date(timeIntervalSince1970: 1_700_000_001)
            )
        )
        let projectionPath = ".xcircuite/runs/\(runID)/actions.jsonl"
        try Data("tampered\n".utf8).write(
            to: root.appending(path: projectionPath),
            options: .atomic
        )

        do {
            try await store.appendRunAction(
                FlowRunActionRecord(
                    actionID: "second-action",
                    runID: runID,
                    actor: FlowRunActor(kind: .system, identifier: "test"),
                    actionKind: "review.inspect",
                    status: .succeeded,
                    createdAt: Date(timeIntervalSince1970: 1_700_000_002)
                )
            )
            Issue.record("Expected the tampered action projection to block append.")
        } catch let error as FlowRunLedgerPersistenceError {
            guard case .artifactIntegrityFailure(let path, let reason) = error else {
                Issue.record("Unexpected persistence error: \(error.localizedDescription)")
                return
            }
            #expect(path == projectionPath)
            #expect(reason == "decision-projection-mismatch")
        }
        let ledger = try await store.loadRunLedgerForReview(runID: runID)
        #expect(ledger.actions.map(\.actionID) == ["first-action"])
    }

    private func makeTemporaryRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString,
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func makeLedger(
        runID: String,
        revision: Int = 0
    ) throws -> FlowRunLedger {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let manifest = try FlowRunManifest(
            runID: runID,
            status: revision == 0 ? .created : .running,
            revision: revision,
            actor: FlowRunActor(kind: .system, identifier: "test"),
            createdAt: now,
            updatedAt: now,
            startedAt: revision == 0 ? nil : now
        )
        return FlowRunLedger(
            runID: runID,
            runManifest: manifest,
            stages: []
        )
    }

    private func makeRetainedArtifactBinding(
        path: String,
        store: XcircuiteWorkspaceStore
    ) throws -> FlowArtifactBinding {
        let data = Data(path.utf8)
        let destination = store.projectRoot.appending(path: path)
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: destination, options: .atomic)
        return try makeArtifactBinding(
            logicalID: path.replacingOccurrences(of: "/", with: "-"),
            path: path,
            content: data,
            rootID: store.artifactRootID,
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .report,
                format: .json
            )
        )
    }

    private func makeActionArtifactBinding(
        runID: String,
        name: String,
        content: Data,
        rootID: ArtifactRootID
    ) throws -> FlowArtifactBinding {
        let path = ".xcircuite/runs/\(runID)/\(name)"
        return try makeArtifactBinding(
            logicalID: name.replacingOccurrences(of: "/", with: "-"),
            path: path,
            content: content,
            rootID: rootID,
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            )
        )
    }

    private func makeApprovalArtifactBinding(
        approval: FlowApprovalRecord,
        content: Data,
        rootID: ArtifactRootID
    ) throws -> FlowArtifactBinding {
        try makeArtifactBinding(
            logicalID: "approval-\(approval.stageID)",
            path: ".xcircuite/runs/\(approval.runID)/approvals/\(approval.stageID).json",
            content: content,
            rootID: rootID,
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            )
        )
    }

    private func makeArtifactBinding(
        logicalID: String,
        path: String,
        content: Data,
        rootID: ArtifactRootID,
        descriptor: ArtifactDescriptor,
        producer: ProducerIdentity? = nil
    ) throws -> FlowArtifactBinding {
        let digestHex = SHA256.hash(data: content)
            .map { String(format: "%02x", $0) }
            .joined()
        let reference = try ArtifactReference(
            digest: ContentDigest(
                algorithm: .sha256,
                hexadecimalValue: digestHex
            ),
            byteCount: UInt64(content.count),
            descriptor: descriptor
        )
        return try FlowArtifactBinding(
            logicalID: logicalID,
            reference: reference,
            availability: .local(
                artifactID: reference.id,
                rootID: rootID,
                relativePath: ArtifactRelativePath(
                    segments: path.split(separator: "/").map(String.init)
                )
            ),
            producer: producer
        )
    }

    private func appendActionArtifact(
        content: Data,
        binding: FlowArtifactBinding,
        action: FlowRunActionRecord,
        using store: XcircuiteWorkspaceStore
    ) async throws -> FlowRunLedger {
        try await store.appendActionArtifact(
            content: content,
            logicalID: binding.logicalID,
            relativePath: binding.requireLocalRelativePath(),
            descriptor: binding.descriptor,
            producer: binding.producer,
            action: action
        )
    }

    private func appendApprovalArtifact(
        content: Data,
        binding: FlowArtifactBinding,
        approval: FlowApprovalRecord,
        action: FlowRunActionRecord,
        using store: XcircuiteWorkspaceStore
    ) async throws -> FlowRunLedger {
        try await store.appendApprovalArtifact(
            content: content,
            logicalID: binding.logicalID,
            relativePath: binding.requireLocalRelativePath(),
            descriptor: binding.descriptor,
            producer: binding.producer,
            approval: approval,
            action: action
        )
    }

    private func makeAction(
        actionID: String,
        runID: String,
        output: ArtifactReference
    ) -> FlowRunActionRecord {
        FlowRunActionRecord(
            actionID: actionID,
            runID: runID,
            actor: FlowRunActor(kind: .system, identifier: "test"),
            actionKind: "review.retain",
            status: .succeeded,
            outputs: [output],
            createdAt: Date(timeIntervalSince1970: 1_700_000_001)
        )
    }

    private func finalizeSuccessfulRun(
        runID: String,
        retainedArtifacts: [FlowArtifactBinding],
        completedAt: Date,
        store: XcircuiteWorkspaceStore
    ) async throws -> FlowRunLedger {
        var initial = try makeLedger(runID: runID)
        initial.artifacts = retainedArtifacts
        initial.runManifest = try manifest(
            from: initial.runManifest,
            artifacts: retainedArtifacts
        )
        try await store.saveRunLedger(initial)
        let coordinator = FlowRunLedgerCoordinator(persistence: store)
        _ = try await coordinator.transition(
            runID: runID,
            to: .running,
            at: completedAt.addingTimeInterval(-2)
        )
        return try await coordinator.finalize(
            runID: runID,
            status: .succeeded,
            stages: [
                FlowStageResult(
                    stageID: "verification",
                    status: .succeeded
                ),
            ],
            toolchain: FlowToolchainManifest(
                runID: runID,
                stages: [
                    FlowToolchainStageRecord(
                        stageID: "verification",
                        executorToolID: "test-verifier"
                    ),
                ]
            ),
            evidence: EvidenceManifest(
                id: EvidenceManifestID(high: 1, low: 3),
                provenance: try ExecutionProvenance(
                    producer: ProducerIdentity(
                        kind: .engine,
                        identifier: "test-verifier",
                        version: "1"
                    ),
                    inputs: retainedArtifacts.map(\.reference),
                    startedAt: completedAt.addingTimeInterval(-1),
                    completedAt: completedAt
                ),
                artifacts: retainedArtifacts.map(\.reference)
            ),
            artifacts: retainedArtifacts,
            at: completedAt
        )
    }

    private func manifest(
        from manifest: FlowRunManifest,
        artifacts: [FlowArtifactBinding],
        revision: Int? = nil
    ) throws -> FlowRunManifest {
        try FlowRunManifest(
            runID: manifest.runID,
            status: manifest.status,
            revision: revision ?? manifest.revision,
            actor: manifest.actor,
            intent: manifest.intent,
            parentRunID: manifest.parentRunID,
            createdAt: manifest.createdAt,
            updatedAt: manifest.updatedAt,
            startedAt: manifest.startedAt,
            finishedAt: manifest.finishedAt,
            artifacts: artifacts
        )
    }

    private func progressEvent(runID: String, sequence: Int) -> FlowRunProgressEvent {
        FlowRunProgressEvent(
            runID: runID,
            sequence: sequence,
            kind: .runStarted,
            runStatus: .running,
            message: "writer-\(sequence)"
        )
    }

    private func artifactReferenceOrder(
        _ lhs: ArtifactReference,
        _ rhs: ArtifactReference
    ) -> Bool {
        if lhs.id.description != rhs.id.description {
            return lhs.id.description < rhs.id.description
        }
        if lhs.descriptor.role.rawValue != rhs.descriptor.role.rawValue {
            return lhs.descriptor.role.rawValue < rhs.descriptor.role.rawValue
        }
        if lhs.descriptor.kind.rawValue != rhs.descriptor.kind.rawValue {
            return lhs.descriptor.kind.rawValue < rhs.descriptor.kind.rawValue
        }
        return lhs.descriptor.format.rawValue < rhs.descriptor.format.rawValue
    }

    private func writeRawLedger(_ ledger: FlowRunLedger, root: URL) throws {
        let url = root.appending(path: ".xcircuite/runs/\(ledger.runID)/ledger.json")
        try sortedEncoder().encode(ledger).write(to: url, options: .atomic)
    }

    private func sortedEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private func capture(
        _ operation: @Sendable () async throws -> Void
    ) async -> Result<Void, Error> {
        do {
            try await operation()
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    private func remove(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            Issue.record("Failed to clean up temporary workspace: \(error.localizedDescription)")
        }
    }
}

private extension Result where Success == Void, Failure == Error {
    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }

    var isConcurrentUpdate: Bool {
        guard case .failure(let error) = self,
              let persistenceError = error as? FlowRunLedgerPersistenceError,
              case .concurrentUpdate = persistenceError else {
            return false
        }
        return true
    }
}
