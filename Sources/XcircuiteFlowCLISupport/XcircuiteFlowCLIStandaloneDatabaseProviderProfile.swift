import Foundation
import Xcircuite

public struct XcircuiteFlowCLIStandaloneDatabaseProviderProfile:
    Codable,
    Sendable,
    Hashable
{
    public enum Kind: String, Codable, Sendable, Hashable {
        case managedLocalSQLite = "managed-local-sqlite"
    }

    public let profileID: XcircuiteDatabaseProviderProfileID
    public let kind: Kind
    public let rootDirectoryPath: String

    public init(
        profileID: XcircuiteDatabaseProviderProfileID,
        kind: Kind = .managedLocalSQLite,
        rootDirectoryPath: String
    ) throws(XcircuiteFlowCLIStandaloneDatabaseHostConfigurationError) {
        guard rootDirectoryPath.hasPrefix("/") else {
            throw .relativeProviderRoot(
                profileID: profileID.rawValue,
                path: rootDirectoryPath
            )
        }
        self.profileID = profileID
        self.kind = kind
        self.rootDirectoryPath = rootDirectoryPath
    }

    private enum CodingKeys: String, CodingKey {
        case profileID
        case kind
        case rootDirectoryPath
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                profileID: container.decode(
                    XcircuiteDatabaseProviderProfileID.self,
                    forKey: .profileID
                ),
                kind: container.decode(Kind.self, forKey: .kind),
                rootDirectoryPath: container.decode(
                    String.self,
                    forKey: .rootDirectoryPath
                )
            )
        } catch let error as DecodingError {
            throw error
        } catch {
            throw DecodingError.dataCorrupted(
                .init(
                    codingPath: container.codingPath,
                    debugDescription: String(describing: error)
                )
            )
        }
    }
}
