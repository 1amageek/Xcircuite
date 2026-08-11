import Foundation
import Testing
import Xcircuite
import XcircuiteFlowCLISupport

@Suite("Workspace initialization CLI")
struct XcircuiteFlowCLIWorkspaceInitializationTests {
    @Test("initialization creates and idempotently reopens one canonical manifest")
    func initializesAndReopensCanonicalManifest() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "workspace-initialization-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { remove(root) }

        let firstText = try await XcircuiteFlowCLICommand.run(arguments: [
            "initialize-workspace",
            "--project-root",
            root.path(percentEncoded: false),
        ])
        let first = try JSONDecoder().decode(
            XcircuiteDatabaseMountInspection.self,
            from: Data(firstText.utf8)
        )

        let secondText = try await XcircuiteFlowCLICommand.run(arguments: [
            "initialize-workspace",
            "--project-root",
            root.path(percentEncoded: false),
        ])
        let second = try JSONDecoder().decode(
            XcircuiteDatabaseMountInspection.self,
            from: Data(secondText.utf8)
        )

        #expect(first == second)
        #expect(first.mounts.isEmpty)
        #expect(
            first.projectManifestSchemaVersion
                == XcircuiteProjectManifest.currentSchemaVersion
        )

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        let manifest = try await store.loadManifest()
        #expect(manifest.identity == first.projectIdentity)
        #expect(manifest.databaseMounts.isEmpty)
    }

    @Test("initialization validates an existing canonical manifest")
    func validatesExistingCanonicalManifest() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "workspace-initialization-existing-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { remove(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let expected = try await store.loadManifest()

        let output = try await XcircuiteFlowCLICommand.run(arguments: [
            "initialize-workspace",
            "--project-root",
            root.path(percentEncoded: false),
            "--pretty",
        ])
        let inspection = try JSONDecoder().decode(
            XcircuiteDatabaseMountInspection.self,
            from: Data(output.utf8)
        )

        #expect(inspection.projectIdentity == expected.identity)
        #expect(inspection.mounts == expected.databaseMounts)
    }

    private func remove(_ root: URL) {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record(
                "Failed to clean up workspace initialization fixture: \(error)"
            )
        }
    }
}
