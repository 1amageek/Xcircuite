import CircuiteFoundation
import DesignDatabaseCore

public struct XcircuiteDatabaseCreationRequest: Sendable, Hashable, Codable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let mount: XcircuiteDesignDatabaseMount
    public let genesisRevisionID: DesignRevisionID
    public let operationID: DesignDatabaseOperationID
    public let declaredFeatureCapabilities: DesignCapabilitySet
    public let expectedRequestDigest: ContentDigest?

    public init(
        mount: XcircuiteDesignDatabaseMount,
        genesisRevisionID: DesignRevisionID,
        operationID: DesignDatabaseOperationID,
        declaredFeatureCapabilities: DesignCapabilitySet,
        expectedRequestDigest: ContentDigest? = nil
    ) throws(XcircuiteWorkspaceRuntimeError) {
        guard mount.requestedAuthorization.contains(.read) else {
            throw .invalidDatabaseCreation(
                "The creation mount must request read access so the exact genesis/main binding can be verified."
            )
        }
        for requirement in mount.requiredFeatureCapabilities {
            guard let declared = declaredFeatureCapabilities.descriptors
                    .first(where: {
                        $0.capabilityID == requirement.capabilityID
                    }),
                  declared.versions.intersection(with: requirement.versions)
                    != nil else {
                throw .invalidDatabaseCreation(
                    "The declared capabilities do not satisfy required capability '\(requirement.capabilityID.rawValue)'."
                )
            }
        }
        schemaVersion = Self.currentSchemaVersion
        self.mount = mount
        self.genesisRevisionID = genesisRevisionID
        self.operationID = operationID
        self.declaredFeatureCapabilities = declaredFeatureCapabilities
        self.expectedRequestDigest = expectedRequestDigest
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case mount
        case genesisRevisionID
        case operationID
        case declaredFeatureCapabilities
        case expectedRequestDigest
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database creation request schema version \(Self.currentSchemaVersion)."
            )
        }
        do {
            try self.init(
                mount: container.decode(
                    XcircuiteDesignDatabaseMount.self,
                    forKey: .mount
                ),
                genesisRevisionID: container.decode(
                    DesignRevisionID.self,
                    forKey: .genesisRevisionID
                ),
                operationID: container.decode(
                    DesignDatabaseOperationID.self,
                    forKey: .operationID
                ),
                declaredFeatureCapabilities: container.decode(
                    DesignCapabilitySet.self,
                    forKey: .declaredFeatureCapabilities
                ),
                expectedRequestDigest: container.decodeIfPresent(
                    ContentDigest.self,
                    forKey: .expectedRequestDigest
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
