import Foundation

public enum TimingSTAInputError: Error, LocalizedError, Sendable, Equatable {
    case emptyLibraries
    case emptyRequestedCorners
    case invalidCornerID(String)
    case duplicateRequestedCorner(String)
    case emptyLibraryCorners(Int)
    case duplicateLibraryCorner(libraryIndex: Int, cornerID: String)
    case ambiguousCorner(String)
    case unmappedCorner(String)
    case invalidMaximumInputBytes
    case inputByteCeilingExceeded(byteCount: UInt64, maximum: UInt64)
    case injectedEngineDoesNotSupportInputByteCeiling

    public var errorDescription: String? {
        switch self {
        case .emptyLibraries: "STA requires explicit mapped library inputs."
        case .emptyRequestedCorners: "STA requires explicit selected corner IDs."
        case .invalidCornerID(let id): "STA corner ID must be nonempty: '\(id)'."
        case .duplicateRequestedCorner(let id): "STA selected corner '\(id)' is duplicated."
        case .emptyLibraryCorners(let index): "STA library \(index) requires explicit supported corner IDs."
        case .duplicateLibraryCorner(let index, let id): "STA library \(index) declares corner '\(id)' more than once."
        case .ambiguousCorner(let id): "STA corner '\(id)' is mapped to multiple library inputs."
        case .unmappedCorner(let id): "STA selected corner '\(id)' has no mapped library input."
        case .invalidMaximumInputBytes: "STA input byte ceiling must be positive."
        case .inputByteCeilingExceeded(let byteCount, let maximum):
            "STA exact input has \(byteCount) bytes, exceeding the requested ceiling \(maximum)."
        case .injectedEngineDoesNotSupportInputByteCeiling:
            "The injected STA engine does not provide the requested native input byte ceiling contract."
        }
    }
}
