import Foundation

public enum ElectricalStandardLayoutImportError: Error, Sendable, Hashable, Codable, LocalizedError {
    case derivedGDSLimitExceeded(maximum: UInt64, actual: UInt64)
    case temporaryExportCleanupFailed(path: String, primary: String?, cleanup: String)
    case stageMismatch
    case missingTechnology
    case missingTechnologyLayerMapping([String])
    case invalidTechnologyLayerMapping(String)
    case unsupportedLayoutFormat(String)
    case invalidTopCell
    case missingElectricalConnectivity
    case malformedGeometry(String)
    case unsupportedRouteGeometry(String)
    case missingPreferredRouteWidth(String)
    case pinAccessUnavailable(String)
    case artifactOutsideProject(String)

    public var errorDescription: String? {
        switch self {
        case let .derivedGDSLimitExceeded(maximum, actual):
            return "Derived GDS exceeds its publication byte limit: \(actual) > \(maximum)."
        case let .temporaryExportCleanupFailed(path, primary, cleanup):
            return "Temporary layout export cleanup failed at \(path): \(cleanup)." +
                (primary.map { " Original failure: \($0)." } ?? "")
        case .stageMismatch:
            return "Electrical standard-layout import stage does not match the requested stage."
        case .missingTechnology:
            return "A verified LEF or equivalent layout technology input is required for standard-layout import."
        case let .missingTechnologyLayerMapping(layers):
            return "The technology input has no explicit GDS layer mapping for: \(layers.joined(separator: ", "))."
        case let .invalidTechnologyLayerMapping(message):
            return "The standard-layout technology layer mapping is invalid: \(message)."
        case let .unsupportedLayoutFormat(format):
            return "Standard layout format is unsupported for electrical import: \(format)."
        case .invalidTopCell:
            return "The standard layout does not contain a usable top cell."
        case .missingElectricalConnectivity:
            return "The standard layout contains no recoverable electrical nets and routed connectivity."
        case let .malformedGeometry(message):
            return "Standard layout geometry is malformed: \(message)"
        case let .unsupportedRouteGeometry(message):
            return "Standard route geometry is unsupported: \(message)."
        case let .missingPreferredRouteWidth(layer):
            return "Default DEF routing requires actual source LEF preferred WIDTH for layer \(layer)."
        case let .pinAccessUnavailable(message):
            return "Standard source pin access is unavailable: \(message)."
        case let .artifactOutsideProject(path):
            return "Standard layout input is outside the project root: \(path)."
        }
    }
}
