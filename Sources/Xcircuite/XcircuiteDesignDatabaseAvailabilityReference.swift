public struct XcircuiteDesignDatabaseAvailabilityReference:
    Sendable,
    Hashable,
    Codable
{
    public static let maximumSegmentCount = 16

    public let namespace: String
    public let segments: [String]

    public init(
        namespace: String,
        segments: [String]
    ) throws(XcircuiteDatabaseMountManifestError) {
        try XcircuiteDatabaseMountTokenValidator.validate(
            namespace,
            field: "databaseMounts.availabilityReference.namespace"
        )
        guard !segments.isEmpty else {
            throw .emptyAvailabilitySegments
        }
        guard segments.count <= Self.maximumSegmentCount else {
            throw .tooManyAvailabilitySegments(
                maximum: Self.maximumSegmentCount,
                actual: segments.count
            )
        }
        for (index, segment) in segments.enumerated() {
            try XcircuiteDatabaseMountTokenValidator.validate(
                segment,
                field: "databaseMounts.availabilityReference.segments[\(index)]"
            )
        }
        self.namespace = namespace
        self.segments = segments
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            namespace: container.decode(String.self, forKey: .namespace),
            segments: container.decode([String].self, forKey: .segments)
        )
    }

    private enum CodingKeys: String, CodingKey {
        case namespace
        case segments
    }
}
