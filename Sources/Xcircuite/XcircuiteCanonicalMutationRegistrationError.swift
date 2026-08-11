public enum XcircuiteCanonicalMutationRegistrationError:
    Error,
    Sendable,
    Equatable
{
    case missingDesignSchemaMember(contributionID: String)
    case missingMutationAdapter(contributionID: String)
    case unsupportedFacet(String)
    case invalidSegmentID(facetID: String, reason: String)
    case compilerConfigurationFailed(
        facetID: String,
        error: XcircuiteCanonicalFacetImportCompilerError
    )
    case compilerFactoryRegistryFailed(
        XcircuiteMutationPlanCompilerFactoryRegistryError
    )
    case domainCompilerConfigurationFailed(
        facetID: String,
        reason: String
    )
}
