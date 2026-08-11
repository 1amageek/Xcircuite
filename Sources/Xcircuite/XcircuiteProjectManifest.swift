import CircuiteFoundation
import DesignFlowKernel
import Foundation

public struct XcircuiteProjectManifest: Sendable, Hashable, Codable {
    public static let currentSchemaVersion = 4

    public let schemaVersion: Int
    public internal(set) var identity: FlowProjectIdentity
    public internal(set) var databaseMounts: [XcircuiteDesignDatabaseMount]
    public internal(set) var files: [FlowArtifactBinding]
    public internal(set) var runs: [FlowRunReference]

    init(
        identity: FlowProjectIdentity,
        databaseMounts: [XcircuiteDesignDatabaseMount] = [],
        files: [FlowArtifactBinding] = [],
        runs: [FlowRunReference] = []
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.identity = identity
        self.databaseMounts = databaseMounts
        self.files = files
        self.runs = runs
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case identity
        case databaseMounts
        case files
        case runs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected project manifest schema version \(Self.currentSchemaVersion)."
            )
        }
        identity = try container.decode(FlowProjectIdentity.self, forKey: .identity)
        databaseMounts = try container.decode(
            [XcircuiteDesignDatabaseMount].self,
            forKey: .databaseMounts
        )
        files = try container.decode([FlowArtifactBinding].self, forKey: .files)
        runs = try container.decode([FlowRunReference].self, forKey: .runs)

        do {
            try validate()
        } catch {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: error.localizedDescription,
                    underlyingError: error
                )
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        try validate()
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(identity, forKey: .identity)
        try container.encode(databaseMounts, forKey: .databaseMounts)
        try container.encode(files, forKey: .files)
        try container.encode(runs, forKey: .runs)
    }

    static func makeDefault(
        displayName: String,
        topDesignName: String = "TOP",
        projectID: String = UUID().uuidString
    ) -> XcircuiteProjectManifest {
        XcircuiteProjectManifest(
            identity: FlowProjectIdentity(
                projectID: projectID,
                displayName: displayName,
                topDesignName: topDesignName
            )
        )
    }

    func validate() throws {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw XcircuiteWorkspaceStoreError.invalidProjectManifest(
                "schemaVersion must be \(Self.currentSchemaVersion)."
            )
        }

        try FlowIdentifierValidator().validate(identity.projectID, kind: .projectID)
        guard !identity.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw XcircuiteWorkspaceStoreError.invalidProjectManifest("identity.displayName must not be empty.")
        }
        guard !identity.topDesignName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw XcircuiteWorkspaceStoreError.invalidProjectManifest("identity.topDesignName must not be empty.")
        }

        var mountIDs: Set<XcircuiteDatabaseMountID> = []
        var mountAliases: Set<XcircuiteDatabaseMountAlias> = []
        var expectedDatabaseIDs: Set<DesignDatabaseID> = []
        for mount in databaseMounts {
            try mount.validate()
            guard mountIDs.insert(mount.mountID).inserted else {
                throw XcircuiteDatabaseMountManifestError.duplicateMountID(mount.mountID)
            }
            guard mountAliases.insert(mount.alias).inserted else {
                throw XcircuiteDatabaseMountManifestError.duplicateMountAlias(mount.alias)
            }
            guard expectedDatabaseIDs.insert(mount.expectedDatabaseID).inserted else {
                throw XcircuiteDatabaseMountManifestError.duplicateExpectedDatabaseID(
                    mount.expectedDatabaseID
                )
            }
        }
        guard databaseMounts == databaseMounts.sorted(by: {
            $0.mountID < $1.mountID
        }) else {
            throw XcircuiteDatabaseMountManifestError.nonCanonicalDatabaseMountOrder
        }

        var runIDs: Set<String> = []
        var runManifestPaths: Set<String> = []
        for reference in runs {
            try FlowIdentifierValidator().validate(reference.runID, kind: .runID)
            let expectedPath = Self.runManifestPath(for: reference.runID)
            guard reference.manifestPath == expectedPath else {
                throw XcircuiteWorkspaceStoreError.invalidProjectManifest(
                    "run '\(reference.runID)' must reference '\(expectedPath)'."
                )
            }
            guard runIDs.insert(reference.runID).inserted else {
                throw XcircuiteWorkspaceStoreError.invalidProjectManifest(
                    "runID '\(reference.runID)' must be unique."
                )
            }
            guard runManifestPaths.insert(reference.manifestPath).inserted else {
                throw XcircuiteWorkspaceStoreError.invalidProjectManifest(
                    "run manifest path '\(reference.manifestPath)' must be unique."
                )
            }
        }
        guard runs == runs.sorted(by: { $0.runID < $1.runID }) else {
            throw XcircuiteWorkspaceStoreError.invalidProjectManifest("runs must be sorted by runID.")
        }

        var filePaths: Set<ArtifactRelativePath> = []
        for binding in files {
            guard case .local(_, _, let relativePath) = binding.availability else {
                throw XcircuiteWorkspaceStoreError.invalidProjectManifest(
                    "project file '\(binding.logicalID)' must have local availability."
                )
            }
            try XcircuiteWorkspaceLayout.validateProjectRelativePath(relativePath.stringValue)
            guard filePaths.insert(relativePath).inserted else {
                throw XcircuiteWorkspaceStoreError.invalidProjectManifest(
                    "file path '\(relativePath.stringValue)' must be unique."
                )
            }
            try FlowIdentifierValidator().validate(binding.logicalID, kind: .artifactID)
            try validateRunManifestProjection(binding, registeredRunIDs: runIDs)
        }
        guard files == files.sorted(by: Self.artifactReferenceOrder) else {
            throw XcircuiteWorkspaceStoreError.invalidProjectManifest(
                "files must be sorted by locator and artifact ID."
            )
        }
    }

    private static func artifactReferenceOrder(
        _ lhs: FlowArtifactBinding,
        _ rhs: FlowArtifactBinding
    ) -> Bool {
        (lhs.path, lhs.logicalID, lhs.reference.id.description)
            < (rhs.path, rhs.logicalID, rhs.reference.id.description)
    }

    private func validateRunManifestProjection(
        _ binding: FlowArtifactBinding,
        registeredRunIDs: Set<String>
    ) throws {
        let components = binding.path.split(separator: "/", omittingEmptySubsequences: false)
        let pathRunID = components.count == 4
            && components[0] == Substring(XcircuiteWorkspaceLayout.directoryName)
            && components[1] == "runs"
            && components[3] == "manifest.json"
            ? String(components[2])
            : nil
        let isProjection = binding.logicalID == "run-manifest"

        guard isProjection || pathRunID == nil else {
            throw XcircuiteWorkspaceStoreError.invalidProjectManifest(
                "canonical run manifest '\(binding.path)' must use logicalID 'run-manifest'."
            )
        }
        guard isProjection else {
            return
        }
        guard let pathRunID,
              registeredRunIDs.contains(pathRunID),
              binding.kind == .other,
              binding.format == .json else {
            throw XcircuiteWorkspaceStoreError.invalidProjectManifest(
                "run manifest projection '\(binding.path)' must identify a registered canonical manifest with integrity metadata."
            )
        }
    }

    static func runManifestPath(for runID: String) -> String {
        "\(XcircuiteWorkspaceLayout.directoryName)/runs/\(runID)/manifest.json"
    }
}
