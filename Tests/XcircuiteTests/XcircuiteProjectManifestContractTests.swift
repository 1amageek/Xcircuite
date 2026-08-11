import Foundation
import CircuiteFoundation
import DesignDatabaseCore
import DesignFlowKernel
import Testing
@testable import Xcircuite

@Suite("Xcircuite project manifest contract")
struct XcircuiteProjectManifestContractTests {
    @Test
    func canonicalFixtureDecodesAndRoundTrips() throws {
        let fixtureURL = try #require(Bundle.module.url(
            forResource: "xcircuite-project-manifest-v4",
            withExtension: "json",
            subdirectory: "Fixtures/ProjectManifest"
        ))
        let data = try Data(contentsOf: fixtureURL)
        let manifest = try JSONDecoder().decode(XcircuiteProjectManifest.self, from: data)

        #expect(manifest.schemaVersion == XcircuiteProjectManifest.currentSchemaVersion)
        #expect(manifest.databaseMounts.map(\.mountID.rawValue) == ["library", "target"])
        #expect(manifest.databaseMounts[0].alias.rawValue == "standard-cells")
        #expect(manifest.databaseMounts[0].necessity == .optional)
        #expect(manifest.databaseMounts[0].cachePolicy == .verifiedCacheAllowed)
        #expect(manifest.databaseMounts[1].requestedAuthorization.grants == [
            .proposeCandidate,
            .read,
        ])
        #expect(manifest.databaseMounts[1].necessity == .required)
        #expect(manifest.databaseMounts[1].cachePolicy == .providerOnly)
        #expect(manifest.databaseMounts[1].requiredFeatureCapabilities.map {
            $0.capabilityID.rawValue
        } == ["design.query", "design.revision"])
        #expect(manifest.files.count == 1)
        let sourceNetlist = manifest.files[0]
        #expect(sourceNetlist.logicalID == "source-netlist")
        #expect(sourceNetlist.reference.descriptor.role == .input)
        #expect(sourceNetlist.reference.descriptor.kind == .netlist)
        #expect(sourceNetlist.reference.descriptor.format == .spice)
        #expect(sourceNetlist.reference.id == sourceNetlist.availability.artifactID)
        guard case .local(let artifactID, let rootID, let relativePath) = sourceNetlist.availability else {
            Issue.record("The canonical project file must have local availability.")
            return
        }
        #expect(artifactID == sourceNetlist.reference.id)
        #expect(rootID.rawValue == "xcircuite-project")
        #expect(relativePath.stringValue == "netlists/top.spice")

        let encoded = try JSONEncoder().encode(manifest)
        #expect(try JSONDecoder().decode(XcircuiteProjectManifest.self, from: encoded) == manifest)
    }

    @Test
    func versionTwoSchemaIsRejected() throws {
        let obsolete = Data(
            """
            {
              "schemaVersion": 2,
              "identity": {
                "projectID": "obsolete-project",
                "displayName": "Obsolete",
                "topDesignName": "TOP"
              },
              "files": [],
              "runs": []
            }
            """.utf8
        )

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(XcircuiteProjectManifest.self, from: obsolete)
        }
    }

    @Test
    func mountTokensRejectEmptyAndPhysicalLocatorValues() {
        #expect(throws: XcircuiteDatabaseMountManifestError.emptyToken(
            field: "databaseMounts.mountID"
        )) {
            _ = try XcircuiteDatabaseMountID(rawValue: "")
        }
        #expect(throws: XcircuiteDatabaseMountManifestError.invalidToken(
            field: "databaseMounts.alias",
            value: "active/design"
        )) {
            _ = try XcircuiteDatabaseMountAlias(rawValue: "active/design")
        }
        #expect(throws: XcircuiteDatabaseMountManifestError.invalidToken(
            field: "databaseMounts.availabilityReference.segments[0]",
            value: "file:///tmp/design"
        )) {
            _ = try XcircuiteDesignDatabaseAvailabilityReference(
                namespace: "workspace",
                segments: ["file:///tmp/design"]
            )
        }
        #expect(throws: XcircuiteDatabaseMountManifestError.invalidToken(
            field: "databaseMounts.providerProfileID",
            value: "https://database.example"
        )) {
            _ = try XcircuiteDatabaseProviderProfileID(
                rawValue: "https://database.example"
            )
        }
    }

    @Test
    func duplicateMountIdentityAliasAndDatabaseAreRejectedWithTypedErrors() throws {
        let first = try makeMount(
            mountID: "a-target",
            alias: "target",
            databaseID: DesignDatabaseID(high: 1, low: 1)
        )
        let duplicateMountID = try makeMount(
            mountID: "a-target",
            alias: "dependency",
            databaseID: DesignDatabaseID(high: 2, low: 2)
        )
        #expect(throws: XcircuiteDatabaseMountManifestError.duplicateMountID(
            first.mountID
        )) {
            try makeManifest(databaseMounts: [first, duplicateMountID]).validate()
        }

        let duplicateAlias = try makeMount(
            mountID: "b-dependency",
            alias: "target",
            databaseID: DesignDatabaseID(high: 2, low: 2)
        )
        #expect(throws: XcircuiteDatabaseMountManifestError.duplicateMountAlias(
            first.alias
        )) {
            try makeManifest(databaseMounts: [first, duplicateAlias]).validate()
        }

        let duplicateDatabase = try makeMount(
            mountID: "b-dependency",
            alias: "dependency",
            databaseID: first.expectedDatabaseID
        )
        #expect(throws: XcircuiteDatabaseMountManifestError.duplicateExpectedDatabaseID(
            first.expectedDatabaseID
        )) {
            try makeManifest(databaseMounts: [first, duplicateDatabase]).validate()
        }
    }

    @Test
    func nonCanonicalMountOrderIsRejected() throws {
        let first = try makeMount(
            mountID: "a-target",
            alias: "target",
            databaseID: DesignDatabaseID(high: 1, low: 1)
        )
        let second = try makeMount(
            mountID: "b-dependency",
            alias: "dependency",
            databaseID: DesignDatabaseID(high: 2, low: 2)
        )

        #expect(throws: XcircuiteDatabaseMountManifestError.nonCanonicalDatabaseMountOrder) {
            try makeManifest(databaseMounts: [second, first]).validate()
        }
    }

    @Test
    func requiredCapabilitiesRemainSeparateFromAuthorizationAndCanonical() throws {
        let mountID = try XcircuiteDatabaseMountID(rawValue: "target")
        let query = try makeCapabilityRequirement("design.query")
        let revision = try makeCapabilityRequirement("design.revision")

        #expect(throws: XcircuiteDatabaseMountManifestError
            .nonCanonicalRequiredFeatureCapabilities(mountID)) {
            _ = try makeMount(
                mountID: mountID.rawValue,
                alias: "target",
                databaseID: DesignDatabaseID(high: 1, low: 1),
                requiredFeatureCapabilities: [revision, query]
            )
        }
        #expect(throws: XcircuiteDatabaseMountManifestError
            .duplicateRequiredFeatureCapability(
                mountID: mountID,
                capabilityID: query.capabilityID
            )) {
            _ = try makeMount(
                mountID: mountID.rawValue,
                alias: "target",
                databaseID: DesignDatabaseID(high: 1, low: 1),
                requiredFeatureCapabilities: [query, query]
            )
        }
        let optional = DesignCapabilityRequirement(
            capabilityID: query.capabilityID,
            versions: query.versions,
            necessity: .optional
        )
        #expect(throws: XcircuiteDatabaseMountManifestError
            .nonRequiredFeatureCapability(
                mountID: mountID,
                capabilityID: optional.capabilityID
            )) {
            _ = try makeMount(
                mountID: mountID.rawValue,
                alias: "target",
                databaseID: DesignDatabaseID(high: 1, low: 1),
                requiredFeatureCapabilities: [optional]
            )
        }

        let encoded = try JSONEncoder().encode(
            makeManifest(databaseMounts: [
                try makeMount(
                    mountID: mountID.rawValue,
                    alias: "target",
                    databaseID: DesignDatabaseID(high: 1, low: 1),
                    requiredFeatureCapabilities: [query, revision]
                ),
            ])
        )
        let object = try #require(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        let mounts = try #require(object["databaseMounts"] as? [[String: Any]])
        let encodedMount = try #require(mounts.first)
        #expect(Set(encodedMount.keys) == Set([
            "mountID",
            "alias",
            "providerProfileID",
            "availabilityReference",
            "expectedDatabaseID",
            "requestedAuthorization",
            "requiredFeatureCapabilities",
            "necessity",
            "cachePolicy",
        ]))
        let availability = try #require(
            encodedMount["availabilityReference"] as? [String: Any]
        )
        #expect(Set(availability.keys) == Set(["namespace", "segments"]))
        #expect(encodedMount["requestedAuthorization"] is [String])
        #expect(encodedMount["requiredFeatureCapabilities"] is [[String: Any]])
    }

    @Test
    func workspaceStorePersistsOnlyTheMountConfiguration() async throws {
        let projectRoot = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer {
            do {
                try FileManager.default.removeItem(at: projectRoot)
            } catch {
                Issue.record("Failed to remove test workspace: \(error)")
            }
        }

        let store = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        try await store.createWorkspace()
        let mount = try makeMount(
            mountID: "target",
            alias: "active-design",
            databaseID: DesignDatabaseID(high: 1, low: 1)
        )
        let manifest = try await store.upsertDatabaseMount(mount)

        #expect(try await store.loadManifest() == manifest)
        #expect(manifest.databaseMounts == [mount])
        #expect(
            try await store.removeDatabaseMount(mount.mountID)
                .databaseMounts.isEmpty
        )
        await #expect(throws: XcircuiteDatabaseMountManifestError.mountNotFound(
            mount.mountID
        )) {
            _ = try await store.removeDatabaseMount(mount.mountID)
        }
    }

    @Test
    func mountAndIdentityUpdatesPreserveEachOtherAcrossStoreActors() async throws {
        let projectRoot = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer {
            do {
                try FileManager.default.removeItem(at: projectRoot)
            } catch {
                Issue.record("Failed to remove test workspace: \(error)")
            }
        }
        let firstStore = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        let secondStore = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        try await firstStore.createWorkspace()
        let mount = try makeMount(
            mountID: "target",
            alias: "active-design",
            databaseID: DesignDatabaseID(high: 1, low: 1)
        )

        async let identityUpdate: Void = firstStore.updateTopDesignName("CHIP_TOP")
        async let mountUpdate = secondStore.upsertDatabaseMount(mount)
        _ = try await (identityUpdate, mountUpdate)

        let manifest = try await firstStore.loadManifest()
        #expect(manifest.identity.topDesignName == "CHIP_TOP")
        #expect(manifest.databaseMounts == [mount])
    }

    @Test
    func manifestLoadingPreservesTypedMountValidationErrors() async throws {
        let projectRoot = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer {
            do {
                try FileManager.default.removeItem(at: projectRoot)
            } catch {
                Issue.record("Failed to remove test workspace: \(error)")
            }
        }
        let store = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        try await store.createWorkspace()
        let first = try makeMount(
            mountID: "a-target",
            alias: "target",
            databaseID: DesignDatabaseID(high: 1, low: 1)
        )
        let duplicateAlias = try makeMount(
            mountID: "b-target",
            alias: "target",
            databaseID: DesignDatabaseID(high: 2, low: 2)
        )
        let encoder = JSONEncoder()
        let validObject = try #require(
            JSONSerialization.jsonObject(
                with: encoder.encode(makeManifest(databaseMounts: [first]))
            ) as? [String: Any]
        )
        var invalidObject = validObject
        invalidObject["databaseMounts"] = [
            try #require(
                JSONSerialization.jsonObject(with: encoder.encode(first))
                    as? [String: Any]
            ),
            try #require(
                JSONSerialization.jsonObject(with: encoder.encode(duplicateAlias))
                    as? [String: Any]
            ),
        ]
        let invalidData = try JSONSerialization.data(withJSONObject: invalidObject)
        try await store.write(
            invalidData,
            to: ".xcircuite/\(XcircuiteWorkspaceLayout.manifestFileName)"
        )

        do {
            _ = try await store.loadManifest()
            Issue.record("Invalid mount manifest was accepted.")
        } catch let error as XcircuiteDatabaseMountManifestError {
            #expect(error == .duplicateMountAlias(first.alias))
        } catch {
            Issue.record("Expected typed mount error, received \(error).")
        }
    }

    @Test
    func sharedPhysicalFileProducesExactBindingsWithDistinctRoles() throws {
        let projectRoot = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer {
            do {
                try FileManager.default.removeItem(at: projectRoot)
            } catch {
                Issue.record("Failed to remove test workspace: \(error)")
            }
        }
        let waveformURL = projectRoot.appending(
            path: "waveforms/shared.csv",
            directoryHint: .notDirectory
        )
        try FileManager.default.createDirectory(
            at: waveformURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("waveform".utf8).write(to: waveformURL)

        let builder = StageArtifactReferenceBuilder()
        let input = try builder.reference(
            for: waveformURL,
            projectRoot: projectRoot,
            artifactID: "waveform-input",
            role: .input,
            kind: .waveform,
            format: .csv
        )
        let output = try builder.reference(
            for: waveformURL,
            projectRoot: projectRoot,
            artifactID: "waveform-output",
            role: .output,
            kind: .waveform,
            format: .csv
        )

        #expect(input.logicalID == "waveform-input")
        #expect(output.logicalID == "waveform-output")
        #expect(input.reference.id == output.reference.id)
        #expect(input.reference.digest == output.reference.digest)
        #expect(input.reference.byteCount == 8)
        #expect(input.reference.descriptor == ArtifactDescriptor(
            role: .input,
            kind: .waveform,
            format: .csv
        ))
        #expect(output.reference.descriptor == ArtifactDescriptor(
            role: .output,
            kind: .waveform,
            format: .csv
        ))
        #expect(input.reference != output.reference)
        #expect(input.availability == output.availability)
        #expect(input.reference.id == input.availability.artifactID)
        #expect(output.reference.id == output.availability.artifactID)
        #expect(try input.requireLocalRelativePath().stringValue == "waveforms/shared.csv")
        #expect(try output.requireLocalRelativePath().stringValue == "waveforms/shared.csv")

        let inputManifest = XcircuiteProjectManifest(
            identity: FlowProjectIdentity(
                projectID: "shared-role-project",
                displayName: "Shared role project",
                topDesignName: "TOP"
            ),
            files: [input]
        )
        let outputManifest = XcircuiteProjectManifest(
            identity: inputManifest.identity,
            files: [output]
        )

        try inputManifest.validate()
        try outputManifest.validate()
        #expect(try JSONDecoder().decode(
            XcircuiteProjectManifest.self,
            from: JSONEncoder().encode(inputManifest)
        ) == inputManifest)
        #expect(try JSONDecoder().decode(
            XcircuiteProjectManifest.self,
            from: JSONEncoder().encode(outputManifest)
        ) == outputManifest)

        let duplicatePathManifest = XcircuiteProjectManifest(
            identity: inputManifest.identity,
            files: [input, output]
        )
        #expect(throws: XcircuiteWorkspaceStoreError.invalidProjectManifest(
            "file path 'waveforms/shared.csv' must be unique."
        )) {
            try duplicatePathManifest.validate()
        }
    }

    private func makeManifest(
        databaseMounts: [XcircuiteDesignDatabaseMount]
    ) -> XcircuiteProjectManifest {
        XcircuiteProjectManifest(
            identity: FlowProjectIdentity(
                projectID: "mount-contract-project",
                displayName: "Mount contract project",
                topDesignName: "TOP"
            ),
            databaseMounts: databaseMounts
        )
    }

    private func makeMount(
        mountID: String,
        alias: String,
        databaseID: DesignDatabaseID,
        requiredFeatureCapabilities: [DesignCapabilityRequirement] = []
    ) throws -> XcircuiteDesignDatabaseMount {
        try XcircuiteDesignDatabaseMount(
            mountID: XcircuiteDatabaseMountID(rawValue: mountID),
            alias: XcircuiteDatabaseMountAlias(rawValue: alias),
            providerProfileID: XcircuiteDatabaseProviderProfileID(
                rawValue: "local-sqlite"
            ),
            availabilityReference: XcircuiteDesignDatabaseAvailabilityReference(
                namespace: "workspace",
                segments: ["designs", mountID]
            ),
            expectedDatabaseID: databaseID,
            requestedAuthorization: DesignDatabaseAuthorizationGrantSet([
                .read,
            ]),
            requiredFeatureCapabilities: requiredFeatureCapabilities,
            necessity: .required,
            cachePolicy: .providerOnly
        )
    }

    private func makeCapabilityRequirement(
        _ rawValue: String
    ) throws -> DesignCapabilityRequirement {
        DesignCapabilityRequirement(
            capabilityID: try DesignCapabilityID(rawValue: rawValue),
            versions: try SchemaVersionRange(
                lowerBound: .v1,
                upperBound: .v2
            ),
            necessity: .required
        )
    }
}
