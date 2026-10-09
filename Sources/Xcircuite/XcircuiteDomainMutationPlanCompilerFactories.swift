import LogicDesignDatabaseSchema
import PDKDesignDatabaseSchema

enum XcircuiteDomainMutationPlanCompilerFactories {
    static func make() throws -> [XcircuiteMutationPlanCompilerFactory] {
        let schemaID = try LogicDesignDatabaseSchema.schemaID
        let logic = try LogicDatabaseFacet.allCases.map { facet in
            XcircuiteMutationPlanCompilerFactory(
                schemaID: schemaID,
                facetID: try facet.designFacetID
            ) { context in
                try XcircuiteLogicMutationPlanCompiler(context: context)
            }
        }
        let profile = try XcircuiteMutationPlanCompilerFactory(schemaID: PDKDatabaseProfileSchema.schemaID,
            facetID: PDKDatabaseProfileSchema.facetID) { context in
            try ProfileCanonicalMutationCompiler(context: context)
        }
        return logic + [profile]
    }
}
