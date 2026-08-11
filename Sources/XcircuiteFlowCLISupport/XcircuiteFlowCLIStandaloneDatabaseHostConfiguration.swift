import CircuiteFoundation
import DesignDatabaseCore

public struct XcircuiteFlowCLIStandaloneDatabaseHostConfiguration:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID
    public let availableAuthorization: DesignDatabaseAuthorizationGrantSet
    public let artifactRootID: ArtifactRootID
    public let providerProfiles: [
        XcircuiteFlowCLIStandaloneDatabaseProviderProfile
    ]

    public init(
        authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID,
        availableAuthorization: DesignDatabaseAuthorizationGrantSet,
        artifactRootID: ArtifactRootID,
        providerProfiles: [
            XcircuiteFlowCLIStandaloneDatabaseProviderProfile
        ]
    ) throws(XcircuiteFlowCLIStandaloneDatabaseHostConfigurationError) {
        guard !providerProfiles.isEmpty else {
            throw .emptyProviderProfiles
        }
        var profileIDs: Set<String> = []
        for profile in providerProfiles {
            guard profileIDs.insert(profile.profileID.rawValue).inserted else {
                throw .duplicateProviderProfile(profile.profileID.rawValue)
            }
        }
        guard providerProfiles == providerProfiles.sorted(by: {
            $0.profileID < $1.profileID
        }) else {
            throw .nonCanonicalProviderProfiles
        }
        schemaVersion = Self.currentSchemaVersion
        self.authorizationSubjectScopeID = authorizationSubjectScopeID
        self.availableAuthorization = availableAuthorization
        self.artifactRootID = artifactRootID
        self.providerProfiles = providerProfiles
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case authorizationSubjectScopeID
        case availableAuthorization
        case artifactRootID
        case providerProfiles
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decode(
            Int.self,
            forKey: .schemaVersion
        )
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: String(
                    describing: XcircuiteFlowCLIStandaloneDatabaseHostConfigurationError
                        .unsupportedSchemaVersion(schemaVersion)
                )
            )
        }
        do {
            try self.init(
                authorizationSubjectScopeID: container.decode(
                    DesignAuthorizationSubjectScopeID.self,
                    forKey: .authorizationSubjectScopeID
                ),
                availableAuthorization: container.decode(
                    DesignDatabaseAuthorizationGrantSet.self,
                    forKey: .availableAuthorization
                ),
                artifactRootID: container.decode(
                    ArtifactRootID.self,
                    forKey: .artifactRootID
                ),
                providerProfiles: container.decode(
                    [XcircuiteFlowCLIStandaloneDatabaseProviderProfile].self,
                    forKey: .providerProfiles
                )
            )
        } catch let error as DecodingError {
            throw error
        } catch {
            throw DecodingError.dataCorrupted(
                .init(
                    codingPath: container.codingPath,
                    debugDescription: String(describing: error)
                )
            )
        }
    }
}
