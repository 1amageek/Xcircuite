import CircuiteFoundation
import DesignDatabaseCore
import Xcircuite

public struct XcircuiteFlowCLIDatabaseEditContextRequest:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let baseRevision: DesignRevisionReference
    public let operationID: DesignDatabaseOperationID
    public let editBudget: XcircuiteDesignEditBudget
    public let resolutionBudget: XcircuiteDependencyResolutionBudget
    public let resolvedAt: ExecutionTimestamp

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        baseRevision: DesignRevisionReference,
        operationID: DesignDatabaseOperationID,
        editBudget: XcircuiteDesignEditBudget,
        resolutionBudget: XcircuiteDependencyResolutionBudget,
        resolvedAt: ExecutionTimestamp
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
        self.baseRevision = baseRevision
        self.operationID = operationID
        self.editBudget = editBudget
        self.resolutionBudget = resolutionBudget
        self.resolvedAt = resolvedAt
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
        case baseRevision
        case operationID
        case editBudget
        case resolutionBudget
        case resolvedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Expected database edit-context schema version \(Self.currentSchemaVersion)."
            )
        }
        targetMountID = try container.decode(
            XcircuiteDatabaseMountID.self,
            forKey: .targetMountID
        )
        baseRevision = try container.decode(
            DesignRevisionReference.self,
            forKey: .baseRevision
        )
        operationID = try container.decode(
            DesignDatabaseOperationID.self,
            forKey: .operationID
        )
        editBudget = try container.decode(
            XcircuiteDesignEditBudget.self,
            forKey: .editBudget
        )
        resolutionBudget = try container.decode(
            XcircuiteDependencyResolutionBudget.self,
            forKey: .resolutionBudget
        )
        resolvedAt = try container.decode(
            ExecutionTimestamp.self,
            forKey: .resolvedAt
        )
    }
}
