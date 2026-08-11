public enum XcircuiteMutationPlanCompilerFactoryRegistryError:
    Error,
    Sendable,
    Equatable
{
    case duplicateFactory(schemaID: String, facetID: String)
}
