import Foundation
import STAEngine

public struct TimingSTAFlowInputs: Sendable, Hashable, Codable {
    public var design: XcircuiteFlowInputReference
    public var libraries: [TimingSTALibraryInput]
    public var constraints: XcircuiteFlowInputReference
    public var pdkManifest: XcircuiteFlowInputReference
    public var parasitics: XcircuiteFlowInputReference?
    public var topDesignName: String
    public var processID: String
    public var pdkVersion: String
    public var pdkDigest: String
    public var modeIDs: [String]
    public var cornerIDs: [String]
    public var analysisKinds: [STAAnalysisKind]
    public var requiresPostLayoutInputs: Bool
    public var maximumInputBytes: UInt64?

    public init(
        design: XcircuiteFlowInputReference,
        libraries: [TimingSTALibraryInput],
        constraints: XcircuiteFlowInputReference,
        pdkManifest: XcircuiteFlowInputReference,
        parasitics: XcircuiteFlowInputReference? = nil,
        topDesignName: String,
        processID: String,
        pdkVersion: String,
        pdkDigest: String,
        modeIDs: [String] = ["default"],
        cornerIDs: [String],
        analysisKinds: [STAAnalysisKind] = [.setup, .hold],
        requiresPostLayoutInputs: Bool = false,
        maximumInputBytes: UInt64? = nil
    ) {
        self.design = design
        self.libraries = libraries
        self.constraints = constraints
        self.pdkManifest = pdkManifest
        self.parasitics = parasitics
        self.topDesignName = topDesignName
        self.processID = processID
        self.pdkVersion = pdkVersion
        self.pdkDigest = pdkDigest
        self.modeIDs = modeIDs
        self.cornerIDs = cornerIDs
        self.analysisKinds = analysisKinds
        self.requiresPostLayoutInputs = requiresPostLayoutInputs
        self.maximumInputBytes = maximumInputBytes
    }

    private enum CodingKeys: String, CodingKey {
        case design, libraries, constraints, pdkManifest, parasitics, topDesignName
        case processID, pdkVersion, pdkDigest, modeIDs, cornerIDs, analysisKinds
        case requiresPostLayoutInputs, maximumInputBytes
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        design = try container.decode(XcircuiteFlowInputReference.self, forKey: .design)
        libraries = try container.decode([TimingSTALibraryInput].self, forKey: .libraries)
        constraints = try container.decode(XcircuiteFlowInputReference.self, forKey: .constraints)
        pdkManifest = try container.decode(XcircuiteFlowInputReference.self, forKey: .pdkManifest)
        parasitics = try container.decodeIfPresent(XcircuiteFlowInputReference.self, forKey: .parasitics)
        topDesignName = try container.decode(String.self, forKey: .topDesignName)
        processID = try container.decode(String.self, forKey: .processID)
        pdkVersion = try container.decode(String.self, forKey: .pdkVersion)
        pdkDigest = try container.decode(String.self, forKey: .pdkDigest)
        modeIDs = try container.decode([String].self, forKey: .modeIDs)
        cornerIDs = try container.decode([String].self, forKey: .cornerIDs)
        analysisKinds = try container.decode([STAAnalysisKind].self, forKey: .analysisKinds)
        requiresPostLayoutInputs = try container.decode(Bool.self, forKey: .requiresPostLayoutInputs)
        if container.contains(.maximumInputBytes) {
            let value = try container.decode(UInt64.self, forKey: .maximumInputBytes)
            guard value > 0 else {
                throw DecodingError.dataCorruptedError(forKey: .maximumInputBytes,
                    in: container, debugDescription: "STA input byte ceiling must be positive.")
            }
            maximumInputBytes = value
        } else {
            maximumInputBytes = nil
        }
    }

    public func validateCornerMapping() throws {
        if maximumInputBytes == 0 { throw TimingSTAInputError.invalidMaximumInputBytes }
        guard !libraries.isEmpty else { throw TimingSTAInputError.emptyLibraries }
        guard !cornerIDs.isEmpty else { throw TimingSTAInputError.emptyRequestedCorners }
        var selected = Set<String>()
        for cornerID in cornerIDs {
            guard !cornerID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw TimingSTAInputError.invalidCornerID(cornerID)
            }
            guard selected.insert(cornerID).inserted else {
                throw TimingSTAInputError.duplicateRequestedCorner(cornerID)
            }
        }
        var mapped = Set<String>()
        for (index, library) in libraries.enumerated() {
            guard !library.cornerIDs.isEmpty else { throw TimingSTAInputError.emptyLibraryCorners(index) }
            var supported = Set<String>()
            for cornerID in library.cornerIDs {
                guard !cornerID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw TimingSTAInputError.invalidCornerID(cornerID)
                }
                guard supported.insert(cornerID).inserted else {
                    throw TimingSTAInputError.duplicateLibraryCorner(libraryIndex: index, cornerID: cornerID)
                }
                guard mapped.insert(cornerID).inserted else {
                    throw TimingSTAInputError.ambiguousCorner(cornerID)
                }
            }
        }
        for cornerID in cornerIDs where !mapped.contains(cornerID) {
            throw TimingSTAInputError.unmappedCorner(cornerID)
        }
    }
}
