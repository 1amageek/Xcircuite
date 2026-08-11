import CircuiteFoundation
import DesignDatabaseCore
import Xcircuite

public struct XcircuiteFlowCLIDatabaseOpenOutput:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let databaseID: DesignDatabaseID
    public let authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID
    public let genesisRevision: DesignRevisionReference
    public let exactMainRevision: DesignRevisionReference
    public let featureCapabilities: DesignCapabilitySet
    public let effectiveAuthorization: DesignDatabaseAuthorizationGrantSet
    public let snapshot: DesignRevisionStateDescriptor
    public let designSchemaBundle: DesignSchemaBundle
    public let directDependencyLock: DesignDependencyLock
    public let projectionSemantics: [DesignProjectionSemanticDescriptor]
    public let materializationBindings: DesignProjectionMaterializationBindingSet

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        databaseID: DesignDatabaseID,
        authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID,
        genesisRevision: DesignRevisionReference,
        exactMainRevision: DesignRevisionReference,
        featureCapabilities: DesignCapabilitySet,
        effectiveAuthorization: DesignDatabaseAuthorizationGrantSet,
        snapshot: DesignRevisionStateDescriptor,
        designSchemaBundle: DesignSchemaBundle,
        directDependencyLock: DesignDependencyLock,
        projectionSemantics: [DesignProjectionSemanticDescriptor],
        materializationBindings: DesignProjectionMaterializationBindingSet
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
        self.databaseID = databaseID
        self.authorizationSubjectScopeID = authorizationSubjectScopeID
        self.genesisRevision = genesisRevision
        self.exactMainRevision = exactMainRevision
        self.featureCapabilities = featureCapabilities
        self.effectiveAuthorization = effectiveAuthorization
        self.snapshot = snapshot
        self.designSchemaBundle = designSchemaBundle
        self.directDependencyLock = directDependencyLock
        self.projectionSemantics = projectionSemantics
        self.materializationBindings = materializationBindings
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
        case databaseID
        case authorizationSubjectScopeID
        case genesisRevision
        case exactMainRevision
        case featureCapabilities
        case effectiveAuthorization
        case snapshot
        case designSchemaBundle
        case directDependencyLock
        case projectionSemantics
        case materializationBindings
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database open output schema version \(Self.currentSchemaVersion)."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        databaseID = try container.decode(
            DesignDatabaseID.self,
            forKey: .databaseID
        )
        authorizationSubjectScopeID = try container.decode(
            DesignAuthorizationSubjectScopeID.self,
            forKey: .authorizationSubjectScopeID
        )
        genesisRevision = try container.decode(
            DesignRevisionReference.self,
            forKey: .genesisRevision
        )
        exactMainRevision = try container.decode(
            DesignRevisionReference.self,
            forKey: .exactMainRevision
        )
        featureCapabilities = try container.decode(
            DesignCapabilitySet.self,
            forKey: .featureCapabilities
        )
        effectiveAuthorization = try container.decode(
            DesignDatabaseAuthorizationGrantSet.self,
            forKey: .effectiveAuthorization
        )
        snapshot = try container.decode(
            DesignRevisionStateDescriptor.self,
            forKey: .snapshot
        )
        designSchemaBundle = try container.decode(
            DesignSchemaBundle.self,
            forKey: .designSchemaBundle
        )
        directDependencyLock = try container.decode(
            DesignDependencyLock.self,
            forKey: .directDependencyLock
        )
        projectionSemantics = try container.decode(
            [DesignProjectionSemanticDescriptor].self,
            forKey: .projectionSemantics
        )
        materializationBindings = try container.decode(
            DesignProjectionMaterializationBindingSet.self,
            forKey: .materializationBindings
        )
    }
}
