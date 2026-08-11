import CircuiteFoundation
import DesignDatabaseCore
import Foundation
import Testing
@testable import Xcircuite
import XcircuiteFlowCLISupport

@Suite("Standalone database CLI composition", .serialized)
struct XcircuiteFlowCLIStandaloneCompositionTests {
    @Test(
        "standalone configuration creates and reopens an exact database mount",
        .timeLimit(.minutes(2))
    )
    func createsAndOpensDatabaseThroughStandaloneComposition() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "standalone-database-cli-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: root)
        try await workspaceStore.createWorkspace()
        let profileID = try XcircuiteDatabaseProviderProfileID(
            rawValue: "managed-local-sqlite"
        )
        let configuration = try standaloneConfiguration(
            profileID: profileID,
            providerRoot: root.appending(
                path: "database-storage",
                directoryHint: .isDirectory
            )
        )
        let configurationPath = root.appending(
            path: "database-host.json"
        )
        try JSONEncoder().encode(configuration).write(
            to: configurationPath,
            options: .atomic
        )

        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 630, low: 1)
        let genesisRevisionID = DesignRevisionID(high: 630, low: 2)
        let mount = try XcircuiteDesignDatabaseMount(
            mountID: mountID,
            alias: XcircuiteDatabaseMountAlias(rawValue: "active-design"),
            providerProfileID: profileID,
            availabilityReference:
                XcircuiteDesignDatabaseAvailabilityReference(
                    namespace: "workspace",
                    segments: ["standalone", "design"]
                ),
            expectedDatabaseID: databaseID,
            requestedAuthorization:
                DesignDatabaseAuthorizationGrantSet([.read]),
            requiredFeatureCapabilities: [],
            necessity: .required,
            cachePolicy: .providerOnly
        )
        let creationRequest = try XcircuiteDatabaseCreationRequest(
            mount: mount,
            genesisRevisionID: genesisRevisionID,
            operationID: DesignDatabaseOperationID(
                rawValue: "create-standalone-design"
            ),
            declaredFeatureCapabilities: DesignCapabilitySet([])
        )
        let creationRequestPath = root.appending(
            path: "create-database.json"
        )
        try JSONEncoder().encode(creationRequest).write(
            to: creationRequestPath,
            options: .atomic
        )

        let creationText = try await XcircuiteFlowCLICommand.run(arguments: [
            "create-database",
            "--project-root",
            root.path(percentEncoded: false),
            "--database-host-config",
            configurationPath.path(percentEncoded: false),
            "--request",
            creationRequestPath.path(percentEncoded: false),
        ])
        let creation = try JSONDecoder().decode(
            XcircuiteFlowCLIDatabaseCreationOutput.self,
            from: try #require(creationText.data(using: .utf8))
        )
        guard case .created(let created) = creation.execution else {
            Issue.record("Standalone creation returned an unknown outcome.")
            return
        }
        #expect(creation.mountPersistence == .persisted)
        #expect(created.databaseID == databaseID)
        #expect(created.genesisRevision.revisionID == genesisRevisionID)
        #expect(try await workspaceStore.loadManifest().databaseMounts == [mount])

        let openRequestPath = root.appending(path: "open-database.json")
        try JSONEncoder().encode(
            XcircuiteFlowCLIDatabaseOpenRequest(targetMountID: mountID)
        ).write(to: openRequestPath, options: .atomic)
        let openText = try await XcircuiteFlowCLICommand.run(arguments: [
            "open-database-mount",
            "--project-root",
            root.path(percentEncoded: false),
            "--request",
            openRequestPath.path(percentEncoded: false),
            "--database-host-config",
            configurationPath.path(percentEncoded: false),
        ])
        let opened = try JSONDecoder().decode(
            XcircuiteFlowCLIDatabaseOpenOutput.self,
            from: try #require(openText.data(using: .utf8))
        )

        #expect(opened.databaseID == databaseID)
        #expect(opened.exactMainRevision == created.exactMainRevision)
        #expect(opened.snapshot.revision == created.exactMainRevision)
        #expect(opened.effectiveAuthorization == mount.requestedAuthorization)
    }

    @Test("standalone configuration rejects database storage under .xcircuite")
    func rejectsProviderRootInsideWorkspaceMetadata() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "standalone-database-root-rejection-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: root)
        try await workspaceStore.createWorkspace()
        let profileID = try XcircuiteDatabaseProviderProfileID(
            rawValue: "managed-local-sqlite"
        )
        let configuration = try standaloneConfiguration(
            profileID: profileID,
            providerRoot: root.appending(
                path: ".xcircuite/databases",
                directoryHint: .isDirectory
            )
        )
        let configurationPath = root.appending(
            path: "invalid-database-host.json"
        )
        try JSONEncoder().encode(configuration).write(
            to: configurationPath,
            options: .atomic
        )

        await #expect(throws: XcircuiteFlowCLIError.self) {
            _ = try await XcircuiteFlowCLICommand.run(arguments: [
                "open-database-mount",
                "--project-root",
                root.path(percentEncoded: false),
                "--database-host-config",
                configurationPath.path(percentEncoded: false),
                "--request",
                root.appending(path: "unused.json").path(percentEncoded: false),
            ])
        }
    }

    private func standaloneConfiguration(
        profileID: XcircuiteDatabaseProviderProfileID,
        providerRoot: URL
    ) throws -> XcircuiteFlowCLIStandaloneDatabaseHostConfiguration {
        try XcircuiteFlowCLIStandaloneDatabaseHostConfiguration(
            authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID(
                high: 630,
                low: 3
            ),
            availableAuthorization:
                DesignDatabaseAuthorizationGrantSet([.read]),
            artifactRootID: ArtifactRootID(rawValue: "standalone-project"),
            providerProfiles: [
                try XcircuiteFlowCLIStandaloneDatabaseProviderProfile(
                    profileID: profileID,
                    rootDirectoryPath: providerRoot.path(
                        percentEncoded: false
                    )
                ),
            ]
        )
    }

    private func remove(_ root: URL) {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record(
                "Failed to clean up standalone database CLI fixture: \(error)"
            )
        }
    }
}
