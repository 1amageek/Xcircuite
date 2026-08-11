import DesignFlowKernel

public struct XcircuiteDatabaseMountInspection:
    Sendable,
    Hashable,
    Codable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let projectManifestSchemaVersion: Int
    public let projectIdentity: FlowProjectIdentity
    public let mounts: [XcircuiteDesignDatabaseMount]

    public init(projectManifest: XcircuiteProjectManifest) {
        schemaVersion = Self.currentSchemaVersion
        projectManifestSchemaVersion = projectManifest.schemaVersion
        projectIdentity = projectManifest.identity
        mounts = projectManifest.databaseMounts
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database mount inspection schema version \(Self.currentSchemaVersion)."
            )
        }
        let projectManifestSchemaVersion = try container.decode(
            Int.self,
            forKey: .projectManifestSchemaVersion
        )
        guard projectManifestSchemaVersion
                == XcircuiteProjectManifest.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .projectManifestSchemaVersion,
                in: container,
                debugDescription: "Expected project manifest schema version \(XcircuiteProjectManifest.currentSchemaVersion)."
            )
        }
        let projectIdentity = try container.decode(
            FlowProjectIdentity.self,
            forKey: .projectIdentity
        )
        let mounts = try container.decode(
            [XcircuiteDesignDatabaseMount].self,
            forKey: .mounts
        )
        do {
            try XcircuiteProjectManifest(
                identity: projectIdentity,
                databaseMounts: mounts
            ).validate()
        } catch {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "The database mount inspection is not canonical.",
                    underlyingError: error
                )
            )
        }

        self.schemaVersion = schemaVersion
        self.projectManifestSchemaVersion = projectManifestSchemaVersion
        self.projectIdentity = projectIdentity
        self.mounts = mounts
    }

    public func encode(to encoder: any Encoder) throws {
        try XcircuiteProjectManifest(
            identity: projectIdentity,
            databaseMounts: mounts
        ).validate()
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(
            projectManifestSchemaVersion,
            forKey: .projectManifestSchemaVersion
        )
        try container.encode(projectIdentity, forKey: .projectIdentity)
        try container.encode(mounts, forKey: .mounts)
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case projectManifestSchemaVersion
        case projectIdentity
        case mounts
    }
}
