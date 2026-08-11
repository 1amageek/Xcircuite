import CircuiteFoundation
import DesignDatabaseCore

public struct XcircuiteDesignDatabaseMount:
    Sendable,
    Hashable,
    Codable
{
    public let mountID: XcircuiteDatabaseMountID
    public let alias: XcircuiteDatabaseMountAlias
    public let providerProfileID: XcircuiteDatabaseProviderProfileID
    public let availabilityReference: XcircuiteDesignDatabaseAvailabilityReference
    public let expectedDatabaseID: DesignDatabaseID
    public let requestedAuthorization: DesignDatabaseAuthorizationGrantSet
    public let requiredFeatureCapabilities: [DesignCapabilityRequirement]
    public let necessity: XcircuiteDatabaseMountNecessity
    public let cachePolicy: XcircuiteDatabaseCachePolicy

    public init(
        mountID: XcircuiteDatabaseMountID,
        alias: XcircuiteDatabaseMountAlias,
        providerProfileID: XcircuiteDatabaseProviderProfileID,
        availabilityReference: XcircuiteDesignDatabaseAvailabilityReference,
        expectedDatabaseID: DesignDatabaseID,
        requestedAuthorization: DesignDatabaseAuthorizationGrantSet,
        requiredFeatureCapabilities: [DesignCapabilityRequirement],
        necessity: XcircuiteDatabaseMountNecessity,
        cachePolicy: XcircuiteDatabaseCachePolicy
    ) throws(XcircuiteDatabaseMountManifestError) {
        self.mountID = mountID
        self.alias = alias
        self.providerProfileID = providerProfileID
        self.availabilityReference = availabilityReference
        self.expectedDatabaseID = expectedDatabaseID
        self.requestedAuthorization = requestedAuthorization
        self.requiredFeatureCapabilities = requiredFeatureCapabilities
        self.necessity = necessity
        self.cachePolicy = cachePolicy
        try validate()
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            mountID: container.decode(XcircuiteDatabaseMountID.self, forKey: .mountID),
            alias: container.decode(XcircuiteDatabaseMountAlias.self, forKey: .alias),
            providerProfileID: container.decode(
                XcircuiteDatabaseProviderProfileID.self,
                forKey: .providerProfileID
            ),
            availabilityReference: container.decode(
                XcircuiteDesignDatabaseAvailabilityReference.self,
                forKey: .availabilityReference
            ),
            expectedDatabaseID: container.decode(
                DesignDatabaseID.self,
                forKey: .expectedDatabaseID
            ),
            requestedAuthorization: container.decode(
                DesignDatabaseAuthorizationGrantSet.self,
                forKey: .requestedAuthorization
            ),
            requiredFeatureCapabilities: container.decode(
                [DesignCapabilityRequirement].self,
                forKey: .requiredFeatureCapabilities
            ),
            necessity: container.decode(
                XcircuiteDatabaseMountNecessity.self,
                forKey: .necessity
            ),
            cachePolicy: container.decode(
                XcircuiteDatabaseCachePolicy.self,
                forKey: .cachePolicy
            )
        )
    }

    func validate() throws(XcircuiteDatabaseMountManifestError) {
        var capabilityIDs: Set<DesignCapabilityID> = []
        for requirement in requiredFeatureCapabilities {
            guard requirement.necessity == .required else {
                throw .nonRequiredFeatureCapability(
                    mountID: mountID,
                    capabilityID: requirement.capabilityID
                )
            }
            guard capabilityIDs.insert(requirement.capabilityID).inserted else {
                throw .duplicateRequiredFeatureCapability(
                    mountID: mountID,
                    capabilityID: requirement.capabilityID
                )
            }
        }
        guard requiredFeatureCapabilities == requiredFeatureCapabilities.sorted(by: {
            $0.capabilityID < $1.capabilityID
        }) else {
            throw .nonCanonicalRequiredFeatureCapabilities(mountID)
        }
    }
}
