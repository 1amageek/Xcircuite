import LogicDesignDatabaseSchema

enum XcircuiteDomainMutationPlanCompilerFactories {
    static func make() throws -> [XcircuiteMutationPlanCompilerFactory] {
        let schemaID = try LogicDesignDatabaseSchema.schemaID
        return try LogicDatabaseFacet.allCases.map { facet in
            XcircuiteMutationPlanCompilerFactory(
                schemaID: schemaID,
                facetID: try facet.designFacetID
            ) { context in
                try XcircuiteLogicMutationPlanCompiler(context: context)
            }
        }
    }
}
