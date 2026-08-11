import CircuiteFoundation
import DesignDatabaseCore

public struct XcircuiteMutationPlanCompilerFactory: Sendable {
    public let schemaID: DesignSchemaID
    public let facetID: DesignFacetID

    private let makeOperation: @Sendable (
        XcircuiteMutationPlanCompilerFactoryContext
    ) throws -> any XcircuiteMutationPlanCompiling

    public init<Compiler: XcircuiteMutationPlanCompiling>(
        schemaID: DesignSchemaID,
        facetID: DesignFacetID,
        make: @escaping @Sendable (
            XcircuiteMutationPlanCompilerFactoryContext
        ) throws -> Compiler
    ) {
        self.schemaID = schemaID
        self.facetID = facetID
        makeOperation = { context in
            try make(context)
        }
    }

    public func makeCompiler(
        _ context: XcircuiteMutationPlanCompilerFactoryContext
    ) throws -> any XcircuiteMutationPlanCompiling {
        try makeOperation(context)
    }
}
