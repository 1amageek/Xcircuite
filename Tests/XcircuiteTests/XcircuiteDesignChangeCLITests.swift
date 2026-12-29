import DesignFlowKernel
import Foundation
import Testing
import Xcircuite
import XcircuiteFlowCLISupport

@Suite("Design change CLI")
struct XcircuiteDesignChangeCLITests {
    @Test("verification CLI requires an exact typed dispatch request")
    func requiresDispatchRequest() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteDesignChangeCLITests-\(UUID().uuidString)"
        )
        defer { remove(root) }

        do {
            _ = try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "verify-design-change",
                    "--project-root", root.path(percentEncoded: false),
                ],
                context: .unavailable
            )
            Issue.record("A dispatch request is required.")
        } catch let error as XcircuiteFlowCLIError {
            guard case .missingOption(let option) = error else {
                Issue.record("Expected a missing option error, received \(error).")
                return
            }
            #expect(option == "--dispatch-request")
        }
        #expect(!FileManager.default.fileExists(atPath: root.path()))
    }

    @Test("verification CLI rejects malformed dispatch JSON before workspace access")
    func rejectsMalformedDispatchRequest() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteDesignChangeCLITests-\(UUID().uuidString)"
        )
        let inputRoot = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteDesignChangeCLIInputs-\(UUID().uuidString)"
        )
        defer {
            remove(root)
            remove(inputRoot)
        }
        try FileManager.default.createDirectory(
            at: inputRoot,
            withIntermediateDirectories: true
        )
        let requestURL = inputRoot.appending(path: "dispatch-request.json")
        let runtimeURL = inputRoot.appending(path: "runtime.json")
        try Data(#"{"schemaVersion":0}"#.utf8).write(
            to: requestURL,
            options: .atomic
        )
        try Data(#"{"schemaVersion":8,"executors":[]}"#.utf8).write(
            to: runtimeURL,
            options: .atomic
        )

        do {
            _ = try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "verify-design-change",
                    "--project-root", root.path(percentEncoded: false),
                    "--dispatch-request", requestURL.path(percentEncoded: false),
                    "--runtime-config", runtimeURL.path(percentEncoded: false),
                ],
                context: .unavailable
            )
            Issue.record("Malformed verification input must fail.")
        } catch let error as XcircuiteFlowCLIError {
            guard case .readFailed(let reason) = error else {
                Issue.record("Expected a typed read failure, received \(error).")
                return
            }
            #expect(reason.contains("--dispatch-request"))
        }
        #expect(!FileManager.default.fileExists(atPath: root.path()))
    }

    @Test("verification help exposes only the common dispatcher contract")
    func helpDescribesCommonDispatcher() async throws {
        let output = try await XcircuiteFlowCLICommand.run(
            arguments: ["verify-design-change", "--help"],
            context: .unavailable
        )

        #expect(output.contains("--dispatch-request"))
        #expect(output.contains("--runtime-config"))
        #expect(output.contains("Every\nrequired stage runs through the configured runtime"))
        #expect(!output.contains("--mode"))
        #expect(!output.contains("change-artifact-id"))
    }

    @Test("an author without any generator submits a change through commands only")
    func submitsHandWrittenChange() async throws {
        let fixture = try await DesignChangeAdmissionFixture.make()
        defer { remove(fixture.root) }
        // Extra whitespace proves that the retained bytes are the authored ones.
        let content = Data("\n  ".utf8) + (try fixture.document())
        let submitted = try await fixture.submit(content)
        let binding = try JSONDecoder().decode(FlowArtifactBinding.self, from: Data(submitted.utf8))
        #expect(try await fixture.store.verifiedData(for: binding) == content)
        #expect(binding.logicalID == "design-change")
    }

    @Test("a rejected change names the defect and stores nothing")
    func rejectsDefectiveSubmission() async throws {
        let fixture = try await DesignChangeAdmissionFixture.make()
        defer { remove(fixture.root) }
        let content = try fixture.document { $0["planningProblem"] = "p" }
        do {
            _ = try await fixture.submit(content)
            Issue.record("An unknown key was accepted.")
        } catch XcircuiteFlowCLIError.designChangeRejected(let reason) {
            #expect(reason.contains("planningProblem"))
            #expect(reason.contains("$"))
        }
        #expect(!fixture.hasStoredChange)
    }

    @Test("a run input named design-change never stands in for an admitted change")
    func rejectsRunInputAsAdmittedChange() async throws {
        let fixture = try await DesignChangeAdmissionFixture.make()
        defer { remove(fixture.root) }
        let changeURL = fixture.root.appending(path: "forged.json")
        try fixture.document().write(to: changeURL, options: .atomic)
        _ = try await XcircuiteFlowCLICommand.run(arguments: [
            "retain-run-input",
            "--project-root", fixture.root.path(percentEncoded: false),
            "--run-id", fixture.runID,
            "--input", changeURL.path(percentEncoded: false),
            "--logical-id", "design-change",
            "--kind", "request",
            "--format", "json",
        ])
        do {
            _ = try await XcircuiteFlowCLICommand.run(
                arguments: [
                    "execute-design-change",
                    "--project-root", fixture.root.path(percentEncoded: false),
                    "--run-id", fixture.runID,
                    "--change-artifact-id", "design-change",
                    "--runtime-config", fixture.runtimeURL.path(percentEncoded: false),
                ],
                context: XcircuiteFlowCLIExecutionContext(databaseHost: UnreachableDatabaseHost())
            )
            Issue.record("An input that was never admitted was executed.")
        } catch XcircuiteFlowCLIError.invalidValue(let option, let value) {
            #expect(option == "--change-artifact-id/--change-path")
            #expect(value.contains("found 0"))
        }
    }

    @Test("the operation catalog lists registered handlers and their input contract")
    func catalogListsRegisteredHandlers() async throws {
        let fixture = try await DesignChangeAdmissionFixture.make()
        defer { remove(fixture.root) }
        let output = try await XcircuiteFlowCLICommand.run(arguments: [
            "list-design-operations",
            "--project-root", fixture.root.path(percentEncoded: false),
            "--runtime-config", fixture.runtimeURL.path(percentEncoded: false),
        ])
        let catalog = try JSONDecoder().decode(XcircuiteOperationCatalog.self, from: Data(output.utf8))
        let registry = try fixture.runtimeSpec.makeOperationRegistry(mutationInputReader: fixture.store)
        #expect(!catalog.operations.isEmpty)
        #expect(catalog.operations.count == registry.stageRegistrations.count
            + registry.mutationRegistrations.count + registry.stageThenImportRegistrations.count)
        for entry in catalog.operations {
            #expect(registry.registration(for: entry.registration.key) == entry.registration)
        }
        let entry = try #require(catalog.operations.first { $0.registration.key == fixture.operationKey })
        #expect(entry.inputSchemaID == fixture.registration.inputSchemaID)
        #expect(entry.requiredVerification == fixture.registration.requiredVerification)
    }

    @Test("an approval without a reviewer kind is refused before the workspace is read")
    func approvalRequiresReviewerKind() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteDesignChangeCLITests-\(UUID().uuidString)"
        )
        do {
            _ = try await XcircuiteFlowCLICommand.run(arguments: [
                "approve-gate",
                "--project-root", root.path(percentEncoded: false),
                "--run-id", "run",
                "--stage-id", "stage",
                "--verdict", "approved",
                "--reviewer", "reviewer",
            ])
            Issue.record("An approval without a reviewer kind was accepted.")
        } catch XcircuiteFlowCLIError.missingOption(let option) {
            #expect(option == "--reviewer-kind")
        }
        #expect(!FileManager.default.fileExists(atPath: root.path()))
    }

    private func remove(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path()) else {
            return
        }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            Issue.record("Failed to remove fixture: \(error.localizedDescription)")
        }
    }
}

/// Fails the test when a rejected request still reaches the database.
private struct UnreachableDatabaseHost: XcircuiteFlowCLIDatabaseHosting {
    func openWorkspace(
        projectRoot: URL,
        manifest: XcircuiteProjectManifest
    ) async throws -> XcircuiteWorkspaceSession {
        Issue.record("The database was opened for a rejected request.")
        throw CancellationError()
    }
}
