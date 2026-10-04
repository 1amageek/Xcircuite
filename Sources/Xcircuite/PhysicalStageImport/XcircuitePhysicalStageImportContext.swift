import LogicDesignDatabaseSchema
import PDKDesignDatabaseSchema
import StandardCellLibraryDesignDatabaseSchema

/// Caller-owned source scope and resource policy for one physical stage import.
public struct XcircuitePhysicalStageImportContext: Codable, Sendable, Hashable {
    public static let currentSchemaVersion = 1
    public let schemaVersion: Int
    public let sourceLogic: LogicDatabaseExactFacetBinding
    public let sourcePDK: PDKDatabaseFacetSourceBinding
    public let sourceLibrary: StandardCellLibraryFacetSourceBinding
    public let resultLogicalID: String
    public let requestLogicalID: String
    public let snapshotLogicalID: String
    public let defLogicalID: String
    public let manifestLogicalID: String
    public let maximumSourceByteCount: UInt64
    public let maximumGeometryRecordCount: UInt64
    public let maximumDEFByteCount: UInt64
    public let metadata: [String: String]

    public init(sourceLogic: LogicDatabaseExactFacetBinding,
                sourcePDK: PDKDatabaseFacetSourceBinding,
                sourceLibrary: StandardCellLibraryFacetSourceBinding,
                resultLogicalID: String, requestLogicalID: String,
                snapshotLogicalID: String, defLogicalID: String, manifestLogicalID: String,
                maximumSourceByteCount: UInt64, maximumGeometryRecordCount: UInt64,
                maximumDEFByteCount: UInt64, metadata: [String: String] = [:]) {
        schemaVersion = Self.currentSchemaVersion
        self.sourceLogic = sourceLogic; self.sourcePDK = sourcePDK; self.sourceLibrary = sourceLibrary
        self.resultLogicalID = resultLogicalID; self.requestLogicalID = requestLogicalID
        self.snapshotLogicalID = snapshotLogicalID; self.defLogicalID = defLogicalID
        self.manifestLogicalID = manifestLogicalID
        self.maximumSourceByteCount = maximumSourceByteCount
        self.maximumGeometryRecordCount = maximumGeometryRecordCount
        self.maximumDEFByteCount = maximumDEFByteCount; self.metadata = metadata
    }
}
