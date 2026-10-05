import CircuiteFoundation
import DesignFlowKernel

/// Owner evidence of full-mask DEF conversion, separate from tool consumption attestations.
public struct ElectricalStandardLayoutDerivation: Sendable, Hashable, Codable {
    public static let currentConversionPolicy = "primary-def-full-master-mask-gds-v1"
    public let schemaVersion: Int
    public let runID: String
    public let stageID: String
    public let inputArtifacts: [FlowArtifactBinding]
    public let output: FlowArtifactBinding
    public let conversionPolicy: String
    public let publicationByteLimit: UInt64

    public init(runID: String, stageID: String,
                inputArtifacts: [FlowArtifactBinding], output: FlowArtifactBinding, publicationByteLimit: UInt64) throws {
        self.schemaVersion = 1
        self.runID = runID
        self.stageID = stageID
        self.inputArtifacts = inputArtifacts
        self.output = output
        self.publicationByteLimit = publicationByteLimit
        self.conversionPolicy = Self.currentConversionPolicy
        try validate()
    }

    public func validate() throws {
        guard schemaVersion == 1, conversionPolicy == Self.currentConversionPolicy,
              !runID.isEmpty, !stageID.isEmpty,
              output.role == .output, output.kind == .layout, output.format == .gdsii,
              output.byteCount <= publicationByteLimit else {
            throw ElectricalStandardLayoutImportError.malformedGeometry("invalid full-mask derivation identity or output")
        }
        let expected: [(String, ArtifactKind, ArtifactFormat)] = [
            ("electrical-standard-layout-input", .layout, .def),
            ("electrical-standard-cell-library-input", .technology, .lef),
            ("electrical-standard-cell-mask-input", .layout, .gdsii),
        ]
        for (logicalID, kind, format) in expected {
            let matches = inputArtifacts.filter { $0.logicalID == logicalID }
            guard matches.count == 1, let binding = matches.first,
                  binding.kind == kind, binding.format == format else {
                throw ElectricalStandardLayoutImportError.malformedGeometry("derivation source missing or ambiguous: \(logicalID)")
            }
        }
        let technology = inputArtifacts.filter { $0.logicalID == "electrical-standard-technology-input" }
        guard technology.count == 1, let source = technology.first,
              source.kind == .technology, [.lef, .json].contains(source.format),
              Set(inputArtifacts.map(\.logicalID)).count == inputArtifacts.count else {
            throw ElectricalStandardLayoutImportError.malformedGeometry("derivation requires unique retained technology and source bindings")
        }
    }
}
