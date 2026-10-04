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
        requiresPostLayoutInputs: Bool = false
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
    }

    public func validateCornerMapping() throws {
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
