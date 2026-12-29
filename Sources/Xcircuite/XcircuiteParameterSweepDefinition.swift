import DesignFlowKernel

/// An explicit list of parameter points authored by an agent or a person.
///
/// Xcircuite evaluates the points in the given order. It does not generate, reorder,
/// skip, merge, or add points.
public struct XcircuiteParameterSweepDefinition: Codable, Sendable, Hashable {
    /// The schema version accepted by this implementation.
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    /// The agent or person who chose the points.
    public let author: FlowRunActor
    public let points: [XcircuiteParameterSweepPoint]
    public let completionRule: XcircuiteParameterSweepCompletionRule

    public init(
        author: FlowRunActor,
        points: [XcircuiteParameterSweepPoint],
        completionRule: XcircuiteParameterSweepCompletionRule
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.author = author
        self.points = points
        self.completionRule = completionRule
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case author
        case points
        case completionRule
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected parameter sweep schema version \(Self.currentSchemaVersion)."
            )
        }
        author = try container.decode(FlowRunActor.self, forKey: .author)
        points = try container.decode([XcircuiteParameterSweepPoint].self, forKey: .points)
        completionRule = try container.decode(
            XcircuiteParameterSweepCompletionRule.self,
            forKey: .completionRule
        )
    }
}
