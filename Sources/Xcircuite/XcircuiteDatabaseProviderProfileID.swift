public struct XcircuiteDatabaseProviderProfileID:
    Sendable,
    Hashable,
    Codable,
    Comparable,
    CustomStringConvertible
{
    public let rawValue: String

    public var description: String {
        rawValue
    }

    public init(rawValue: String) throws(XcircuiteDatabaseMountManifestError) {
        try XcircuiteDatabaseMountTokenValidator.validate(
            rawValue,
            field: "databaseMounts.providerProfileID"
        )
        self.rawValue = rawValue
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(rawValue: container.decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
