import CircuiteFoundation
import DesignDatabaseCore

public struct XcircuiteMutationPlanCompilerFactoryRegistry: Sendable {
    private struct Key: Sendable, Hashable {
        let schemaID: DesignSchemaID
        let facetID: DesignFacetID
    }

    private let factories: [Key: XcircuiteMutationPlanCompilerFactory]

    public init(
        factories: [XcircuiteMutationPlanCompilerFactory]
    ) throws(XcircuiteMutationPlanCompilerFactoryRegistryError) {
        var indexed: [Key: XcircuiteMutationPlanCompilerFactory] = [:]
        for factory in factories {
            let key = Key(
                schemaID: factory.schemaID,
                facetID: factory.facetID
            )
            guard indexed.updateValue(factory, forKey: key) == nil else {
                throw .duplicateFactory(
                    schemaID: factory.schemaID.rawValue,
                    facetID: factory.facetID.rawValue
                )
            }
        }
        self.factories = indexed
    }

    public func factory(
        schemaID: DesignSchemaID,
        facetID: DesignFacetID
    ) -> XcircuiteMutationPlanCompilerFactory? {
        factories[Key(schemaID: schemaID, facetID: facetID)]
    }
}
