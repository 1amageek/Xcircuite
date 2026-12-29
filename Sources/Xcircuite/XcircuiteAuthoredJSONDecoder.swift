import Foundation

/// Decodes JSON written by a design author and rejects content that would be ignored.
///
/// Foundation decoders drop unknown keys and keep one of several repeated values. Either
/// behavior would execute a change that differs from the one its author wrote.
public struct XcircuiteAuthoredJSONDecoder: Sendable {
    public init() {}

    /// Decodes `type` from `data`.
    ///
    /// - Throws: `XcircuiteAuthoredJSONError` naming the location of the first defect.
    public func decode<Value: Codable>(
        _ type: Value.Type,
        from data: Data
    ) throws(XcircuiteAuthoredJSONError) -> Value {
        // A zero byte identifies UTF-16 and UTF-32, which JSONDecoder would accept.
        guard String(data: data, encoding: .utf8) != nil, !data.contains(0) else {
            throw .unsupportedEncoding
        }
        let authored: Any
        do {
            authored = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw .malformed(error.localizedDescription)
        }
        try rejectDuplicateKeys(in: data)
        let value: Value
        let canonical: Any
        do {
            value = try JSONDecoder().decode(type, from: data)
            canonical = try JSONSerialization.jsonObject(
                with: try JSONEncoder().encode(value),
                options: [.fragmentsAllowed]
            )
        } catch let error as DecodingError {
            throw Self.error(for: error)
        } catch {
            throw .malformed(String(describing: error))
        }
        try rejectUnknownKeys(in: authored, comparedTo: canonical, location: "$")
        return value
    }

    private func rejectUnknownKeys(
        in authored: Any,
        comparedTo canonical: Any,
        location: String
    ) throws(XcircuiteAuthoredJSONError) {
        if let authored = authored as? [String: Any],
           let canonical = canonical as? [String: Any] {
            for key in authored.keys.sorted() {
                guard let value = authored[key] else { continue }
                guard !(value is NSNull) else {
                    throw .invalidValue(
                        location: "\(location).\(key)",
                        reason: "Null is not accepted. Omit the key instead."
                    )
                }
                guard let known = canonical[key] else {
                    throw .unknownKey(key, location: location)
                }
                try rejectUnknownKeys(
                    in: value,
                    comparedTo: known,
                    location: "\(location).\(key)"
                )
            }
        } else if let authored = authored as? [Any],
                  let canonical = canonical as? [Any] {
            guard authored.count == canonical.count else {
                throw .invalidValue(
                    location: location,
                    reason: "The list repeats an element that must be unique."
                )
            }
            for index in authored.indices {
                try rejectUnknownKeys(
                    in: authored[index],
                    comparedTo: canonical[index],
                    location: "\(location)[\(index)]"
                )
            }
        }
    }

    /// Scans syntactically valid JSON for objects that repeat a key.
    ///
    /// - Complexity: O(n) in the number of bytes.
    private func rejectDuplicateKeys(in data: Data) throws(XcircuiteAuthoredJSONError) {
        var scopes: [Scope] = []
        let bytes = [UInt8](data)
        var index = 0
        while index < bytes.count {
            switch bytes[index] {
            case UInt8(ascii: "{"):
                scopes.append(Scope(isObject: true))
            case UInt8(ascii: "["):
                scopes.append(Scope(isObject: false))
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                scopes.removeLast()
            case UInt8(ascii: ","):
                if let last = scopes.indices.last {
                    scopes[last].elementIndex += 1
                }
            case UInt8(ascii: "\""):
                let start = index
                index += 1
                while bytes[index] != UInt8(ascii: "\"") {
                    index += bytes[index] == UInt8(ascii: "\\") ? 2 : 1
                }
                guard let last = scopes.indices.last,
                      scopes[last].isObject,
                      isFollowedByColon(bytes, after: index) else {
                    break
                }
                let key: String
                do {
                    key = try JSONDecoder().decode(String.self, from: Data(bytes[start...index]))
                } catch {
                    throw .malformed(String(describing: error))
                }
                guard scopes[last].keys.insert(key).inserted else {
                    throw .duplicateKey(
                        key,
                        location: "$" + scopes.dropLast().map(\.pathComponent).joined()
                    )
                }
                scopes[last].currentKey = key
            default:
                break
            }
            index += 1
        }
    }

    private func isFollowedByColon(_ bytes: [UInt8], after index: Int) -> Bool {
        var next = index + 1
        while next < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[next]) {
            next += 1
        }
        return next < bytes.count && bytes[next] == UInt8(ascii: ":")
    }

    private static func error(for error: DecodingError) -> XcircuiteAuthoredJSONError {
        switch error {
        case .keyNotFound(let key, let context):
            .invalidValue(
                location: location(context.codingPath),
                reason: "The required key \"\(key.stringValue)\" is missing."
            )
        case .typeMismatch(_, let context), .valueNotFound(_, let context),
             .dataCorrupted(let context):
            .invalidValue(
                location: location(context.codingPath),
                reason: context.debugDescription
            )
        @unknown default:
            .malformed(String(describing: error))
        }
    }

    private static func location(_ path: [any CodingKey]) -> String {
        "$" + path.map { key in
            key.intValue.map { "[\($0)]" } ?? ".\(key.stringValue)"
        }.joined()
    }

    private struct Scope {
        let isObject: Bool
        var keys: Set<String> = []
        var currentKey = ""
        var elementIndex = 0

        var pathComponent: String {
            isObject ? ".\(currentKey)" : "[\(elementIndex)]"
        }
    }
}
