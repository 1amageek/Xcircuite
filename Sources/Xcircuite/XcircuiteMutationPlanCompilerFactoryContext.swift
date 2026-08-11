import CircuiteFoundation
import DesignDatabaseCore

public struct XcircuiteMutationPlanCompilerFactoryContext: Sendable {
    public let inputSchemaID: String
    public let schemaID: DesignSchemaID
    public let schemaVersion: SchemaVersion
    public let adapterVersion: String
    public let targetFacet: DesignFacetID
    public let segmentID: DesignMutationPlanSegmentID
    public let inputReader: any XcircuiteMutationInputReading

    public init(
        inputSchemaID: String,
        schemaID: DesignSchemaID,
        schemaVersion: SchemaVersion,
        adapterVersion: String,
        targetFacet: DesignFacetID,
        segmentID: DesignMutationPlanSegmentID,
        inputReader: any XcircuiteMutationInputReading
    ) {
        self.inputSchemaID = inputSchemaID
        self.schemaID = schemaID
        self.schemaVersion = schemaVersion
        self.adapterVersion = adapterVersion
        self.targetFacet = targetFacet
        self.segmentID = segmentID
        self.inputReader = inputReader
    }
}
