import CircuiteFoundation
import DesignDatabaseCore

public struct XcircuiteCreatedDatabase: Sendable, Hashable, Codable {
    public let mountID: XcircuiteDatabaseMountID
    public let databaseID: DesignDatabaseID
    public let genesisRevision: DesignRevisionReference
    public let exactMainRevision: DesignRevisionReference
    public let designSchemaBundleDigest: ContentDigest
    public let registrationDigest: ContentDigest
    public let requestDigest: ContentDigest
    public let featureCapabilities: DesignCapabilitySet
    public let effectiveAuthorization: DesignDatabaseAuthorizationGrantSet

    public init(
        mountID: XcircuiteDatabaseMountID,
        databaseID: DesignDatabaseID,
        genesisRevision: DesignRevisionReference,
        exactMainRevision: DesignRevisionReference,
        designSchemaBundleDigest: ContentDigest,
        registrationDigest: ContentDigest,
        requestDigest: ContentDigest,
        featureCapabilities: DesignCapabilitySet,
        effectiveAuthorization: DesignDatabaseAuthorizationGrantSet
    ) {
        self.mountID = mountID
        self.databaseID = databaseID
        self.genesisRevision = genesisRevision
        self.exactMainRevision = exactMainRevision
        self.designSchemaBundleDigest = designSchemaBundleDigest
        self.registrationDigest = registrationDigest
        self.requestDigest = requestDigest
        self.featureCapabilities = featureCapabilities
        self.effectiveAuthorization = effectiveAuthorization
    }
}
