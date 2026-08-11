import DFTCore
import LogicDesignDatabaseSchema
import StandardCellLibraryDesignDatabaseSchema
import TimingDesignDatabaseSchema

public struct XcircuiteDFTStageImportContext: Sendable, Hashable, Codable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let sourceLogic: LogicDatabaseExactFacetBinding
    public let sourceLibrary: StandardCellLibraryFacetSourceBinding
    public let sourceTiming: TimingDatabaseFacetSourceBinding?
    public let sourceArtifactLogicalID: String
    public let resultLogicalID: String
    public let atpgConfiguration: DFTATPGConfiguration?
    public let metadata: [String: String]

    public init(
        sourceLogic: LogicDatabaseExactFacetBinding,
        sourceLibrary: StandardCellLibraryFacetSourceBinding,
        sourceTiming: TimingDatabaseFacetSourceBinding? = nil,
        sourceArtifactLogicalID: String,
        resultLogicalID: String = "dft-result",
        atpgConfiguration: DFTATPGConfiguration? = nil,
        metadata: [String: String] = [:]
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.sourceLogic = sourceLogic
        self.sourceLibrary = sourceLibrary
        self.sourceTiming = sourceTiming
        self.sourceArtifactLogicalID = sourceArtifactLogicalID
        self.resultLogicalID = resultLogicalID
        self.atpgConfiguration = atpgConfiguration
        self.metadata = metadata
    }
}
