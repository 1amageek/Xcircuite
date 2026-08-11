import Xcircuite

public struct XcircuiteFlowCLIDatabaseEditContextOutput:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let dependencyGraph: ResolvedDesignDependencyGraph
    public let resolutionEvidence: DesignDependencyResolutionEvidence
    public let editScope: XcircuiteDesignEditScope

    public init(context: XcircuiteResolvedDesignEditContext) {
        schemaVersion = Self.currentSchemaVersion
        dependencyGraph = context.dependencyGraph
        resolutionEvidence = context.resolutionEvidence
        editScope = context.editScope
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case dependencyGraph
        case resolutionEvidence
        case editScope
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database edit-context output schema version \(Self.currentSchemaVersion)."
            )
        }
        dependencyGraph = try container.decode(
            ResolvedDesignDependencyGraph.self,
            forKey: .dependencyGraph
        )
        resolutionEvidence = try container.decode(
            DesignDependencyResolutionEvidence.self,
            forKey: .resolutionEvidence
        )
        editScope = try container.decode(
            XcircuiteDesignEditScope.self,
            forKey: .editScope
        )
    }
}
