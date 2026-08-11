import CircuiteFoundation
import DesignDatabaseCore

public struct XcircuiteCanonicalDesignExportDocument<Payload>:
    Codable,
    Sendable
where Payload: Codable & Sendable {
    public static var currentSchemaVersion: Int { 1 }

    public let schemaVersion: Int
    public let exporterKey: String
    public let documentSchemaID: String
    public let revision: DesignRevisionReference
    public let state: XcircuiteDesignExportState
    public let stateDigest: ContentDigest
    public let designSchemaBundleDigest: ContentDigest
    public let dependencyRootDigest: ContentDigest
    public let semanticDependencyGraphDigest: ContentDigest
    public let facetRoots: [DesignFacetRoot]
    public let payload: Payload

    public init(
        exporterKey: String,
        documentSchemaID: String,
        snapshot: any DesignReadSnapshotReading,
        state: XcircuiteDesignExportState,
        payload: Payload
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.exporterKey = exporterKey
        self.documentSchemaID = documentSchemaID
        revision = snapshot.revision
        self.state = state
        stateDigest = snapshot.stateDigest
        designSchemaBundleDigest = snapshot.designSchemaBundleDigest
        dependencyRootDigest = snapshot.dependencyRootDigest
        semanticDependencyGraphDigest = snapshot.semanticDependencyGraphDigest
        facetRoots = snapshot.facetRoots.sorted {
            $0.facetID.rawValue < $1.facetID.rawValue
        }
        self.payload = payload
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case exporterKey
        case documentSchemaID
        case revision
        case state
        case stateDigest
        case designSchemaBundleDigest
        case dependencyRootDigest
        case semanticDependencyGraphDigest
        case facetRoots
        case payload
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected canonical design export schema version \(Self.currentSchemaVersion)."
            )
        }
        exporterKey = try container.decode(String.self, forKey: .exporterKey)
        guard !exporterKey.isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .exporterKey,
                in: container,
                debugDescription: "Canonical design export requires a non-empty exporter key."
            )
        }
        documentSchemaID = try container.decode(
            String.self,
            forKey: .documentSchemaID
        )
        guard !documentSchemaID.isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .documentSchemaID,
                in: container,
                debugDescription: "Canonical design export requires a non-empty document schema ID."
            )
        }
        revision = try container.decode(
            DesignRevisionReference.self,
            forKey: .revision
        )
        state = try container.decode(
            XcircuiteDesignExportState.self,
            forKey: .state
        )
        stateDigest = try container.decode(
            ContentDigest.self,
            forKey: .stateDigest
        )
        designSchemaBundleDigest = try container.decode(
            ContentDigest.self,
            forKey: .designSchemaBundleDigest
        )
        dependencyRootDigest = try container.decode(
            ContentDigest.self,
            forKey: .dependencyRootDigest
        )
        semanticDependencyGraphDigest = try container.decode(
            ContentDigest.self,
            forKey: .semanticDependencyGraphDigest
        )
        let decodedFacetRoots = try container.decode(
            [DesignFacetRoot].self,
            forKey: .facetRoots
        )
        do {
            facetRoots = try DesignFacetRoot.canonicalizing(decodedFacetRoots)
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .facetRoots,
                in: container,
                debugDescription: String(describing: error)
            )
        }
        guard facetRoots == decodedFacetRoots else {
            throw DecodingError.dataCorruptedError(
                forKey: .facetRoots,
                in: container,
                debugDescription: "Canonical design export facet roots must be sorted."
            )
        }
        payload = try container.decode(Payload.self, forKey: .payload)
    }
}
