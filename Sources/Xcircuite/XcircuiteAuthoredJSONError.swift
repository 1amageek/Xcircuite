import Foundation

/// A reason an authored JSON document cannot be read without losing its meaning.
public enum XcircuiteAuthoredJSONError: Error, Sendable, Equatable, LocalizedError {
    case unsupportedEncoding
    case malformed(String)
    /// An object repeats a key, so one of the values would be dropped silently.
    case duplicateKey(String, location: String)
    /// The schema does not define the key, so its value would be ignored silently.
    case unknownKey(String, location: String)
    case invalidValue(location: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedEncoding:
            "The document is not UTF-8 JSON."
        case .malformed(let reason):
            "The document is not valid JSON: \(reason)"
        case .duplicateKey(let key, let location):
            "Duplicate key \"\(key)\" at \(location)."
        case .unknownKey(let key, let location):
            "Unknown key \"\(key)\" at \(location)."
        case .invalidValue(let location, let reason):
            "Invalid value at \(location): \(reason)"
        }
    }
}
