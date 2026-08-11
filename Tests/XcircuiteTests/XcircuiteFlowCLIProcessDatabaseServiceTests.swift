import CircuiteFoundation
import DesignDatabaseCore
import DesignDatabaseService
import Foundation
import Testing
@testable import Xcircuite
import XcircuiteFlowCLISupport

@Suite("Process database service CLI", .serialized)
struct XcircuiteFlowCLIProcessDatabaseServiceTests {
    @Test("service request decoder rejects an unsupported schema version")
    func serviceRequestRejectsUnsupportedSchemaVersion() throws {
        let data = Data(
            #"{"schemaVersion":2,"targetMountID":"design","maximumSessionCount":1,"maximumFrameByteCount":1024,"maximumMetadataByteCount":128,"maximumPayloadByteCount":512,"maximumQueryFrameByteCount":1024,"maximumQueryMetadataByteCount":128,"maximumQueryRowCount":8,"requestTimeoutMilliseconds":1000}"#.utf8
        )

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(
                XcircuiteFlowCLIDatabaseServiceRequest.self,
                from: data
            )
        }
    }

    @Test(
        "child process serves a real database and exits after ordered shutdown",
        .timeLimit(.minutes(2))
    )
    func servesRealDatabaseAcrossProcessBoundary() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "process-database-service-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer { remove(root) }

        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: root)
        try await workspaceStore.createWorkspace()
        let profileID = try XcircuiteDatabaseProviderProfileID(
            rawValue: "managed-local-sqlite"
        )
        let authorization = DesignDatabaseAuthorizationGrantSet([
            .read,
            .administer,
        ])
        let configuration = try XcircuiteFlowCLIStandaloneDatabaseHostConfiguration(
            authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID(
                high: 640,
                low: 3
            ),
            availableAuthorization: authorization,
            artifactRootID: ArtifactRootID(rawValue: "process-service-project"),
            providerProfiles: [
                try XcircuiteFlowCLIStandaloneDatabaseProviderProfile(
                    profileID: profileID,
                    rootDirectoryPath: root.appending(
                        path: "database-storage",
                        directoryHint: .isDirectory
                    ).path(percentEncoded: false)
                ),
            ]
        )
        let configurationPath = root.appending(path: "database-host.json")
        try JSONEncoder().encode(configuration).write(
            to: configurationPath,
            options: .atomic
        )

        let mountID = try XcircuiteDatabaseMountID(rawValue: "design")
        let databaseID = try DesignDatabaseID(high: 640, low: 1)
        let mount = try XcircuiteDesignDatabaseMount(
            mountID: mountID,
            alias: XcircuiteDatabaseMountAlias(rawValue: "active-design"),
            providerProfileID: profileID,
            availabilityReference:
                XcircuiteDesignDatabaseAvailabilityReference(
                    namespace: "workspace",
                    segments: ["process-service", "design"]
                ),
            expectedDatabaseID: databaseID,
            requestedAuthorization: authorization,
            requiredFeatureCapabilities: [],
            necessity: .required,
            cachePolicy: .providerOnly
        )
        let creationRequest = try XcircuiteDatabaseCreationRequest(
            mount: mount,
            genesisRevisionID: DesignRevisionID(high: 640, low: 2),
            operationID: DesignDatabaseOperationID(
                rawValue: "create-process-service-design"
            ),
            declaredFeatureCapabilities: DesignCapabilitySet([])
        )
        let creationRequestPath = root.appending(path: "create-database.json")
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
            Issue.record("Database creation returned an unknown outcome.")
            return
        }

        let serviceRequest = try XcircuiteFlowCLIDatabaseServiceRequest(
            targetMountID: mountID,
            maximumSessionCount: 2,
            maximumFrameByteCount: 262_144,
            maximumMetadataByteCount: 32_768,
            maximumPayloadByteCount: 196_608,
            maximumQueryFrameByteCount: 262_144,
            maximumQueryMetadataByteCount: 32_768,
            maximumQueryRowCount: 64,
            requestTimeoutMilliseconds: 5_000
        )
        let serviceRequestPath = root.appending(path: "serve-database.json")
        try JSONEncoder().encode(serviceRequest).write(
            to: serviceRequestPath,
            options: .atomic
        )
        let executableURL = try #require(processServiceExecutableURL())
        #expect(FileManager.default.isExecutableFile(atPath: executableURL.path))

        let remoteConfiguration = try serviceRequest.remoteConfiguration()
        let transport = try DesignDatabaseServiceProcessWireTransport(
            executableURL: executableURL,
            arguments: [
                "serve-database",
                "--project-root",
                root.path(percentEncoded: false),
                "--database-host-config",
                configurationPath.path(percentEncoded: false),
                "--request",
                serviceRequestPath.path(percentEncoded: false),
            ],
            maximumFrameByteCount:
                remoteConfiguration.wireCodecBudget.maximumFrameByteCount,
            closeGracePeriod: .seconds(10)
        )
        let remote = RemoteDesignDatabaseService(
            transport: transport,
            configuration: remoteConfiguration
        )

        let negotiation = try await remote.negotiate(
            DesignServiceNegotiationRequest(
                requiredSchemas: [],
                requiredCapabilities: []
            )
        )
        #expect(negotiation.report.isCompatible)
        let serviceSession = try await remote.openSession(
            configuration: DesignDatabaseServiceSessionConfiguration(
                leaseDuration: .seconds(60),
                maximumInFlightOperationCount: 2
            )
        )
        #expect(serviceSession.databaseID == databaseID)
        #expect(serviceSession.authorizationGrants == authorization)
        let mainRevision = try await serviceSession.resolve(.named(.main))
        #expect(mainRevision == created.exactMainRevision)
        let snapshot = try await serviceSession.openSnapshot(at: mainRevision)
        #expect(snapshot.revision == mainRevision)

        let queryBudget = try DesignQueryBudget(
            maximumResultCount: 8,
            maximumNodeFetchCount: 32,
            maximumEncodedReadByteCount: 65_536,
            maximumDecodedByteCount: 65_536,
            maximumOutputByteCount: 65_536,
            maximumWorkCount: 128
        )
        let page = try await serviceSession.query(
            snapshotID: snapshot.snapshotID,
            request: DesignQueryRequest(
                family: .facet,
                maximumPageResultCount: 8,
                budget: queryBudget
            )
        )
        #expect(page.revision == mainRevision)
        #expect(page.rows.isEmpty)
        #expect(try await serviceSession.closeSnapshot(snapshot.snapshotID) == .closed)
        #expect(try await remote.closeSession(serviceSession.id) == .closed)
        #expect(try await remote.shutdown() == .closed)

        let openRequestPath = root.appending(path: "reopen-database.json")
        try JSONEncoder().encode(
            XcircuiteFlowCLIDatabaseOpenRequest(targetMountID: mountID)
        ).write(to: openRequestPath, options: .atomic)
        let reopenedText = try await XcircuiteFlowCLICommand.run(arguments: [
            "open-database-mount",
            "--project-root",
            root.path(percentEncoded: false),
            "--database-host-config",
            configurationPath.path(percentEncoded: false),
            "--request",
            openRequestPath.path(percentEncoded: false),
        ])
        let reopened = try JSONDecoder().decode(
            XcircuiteFlowCLIDatabaseOpenOutput.self,
            from: try #require(reopenedText.data(using: .utf8))
        )
        #expect(reopened.databaseID == databaseID)
        #expect(reopened.exactMainRevision == mainRevision)
    }

    private func remove(_ root: URL) {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record(
                "Failed to clean up process database service fixture: \(error)"
            )
        }
    }

    private func processServiceExecutableURL() -> URL? {
        let packageRoot = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let candidates = [
            packageRoot.appending(
                path: ".build/out/Products/Debug/xcircuite-flow"
            ),
            packageRoot.appending(
                path: ".build/arm64-apple-macosx/debug/xcircuite-flow"
            ),
        ]
        return candidates.first {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }
    }
}
