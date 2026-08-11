import DesignDatabaseService
import Foundation
import Xcircuite

public struct XcircuiteFlowCLIDatabaseServiceRequest:
    Codable,
    Sendable,
    Hashable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let targetMountID: XcircuiteDatabaseMountID
    public let maximumSessionCount: UInt64
    public let maximumFrameByteCount: UInt64
    public let maximumMetadataByteCount: UInt64
    public let maximumPayloadByteCount: UInt64
    public let maximumQueryFrameByteCount: UInt64
    public let maximumQueryMetadataByteCount: UInt64
    public let maximumQueryRowCount: UInt64
    public let requestTimeoutMilliseconds: UInt64

    public init(
        targetMountID: XcircuiteDatabaseMountID,
        maximumSessionCount: UInt64,
        maximumFrameByteCount: UInt64,
        maximumMetadataByteCount: UInt64,
        maximumPayloadByteCount: UInt64,
        maximumQueryFrameByteCount: UInt64,
        maximumQueryMetadataByteCount: UInt64,
        maximumQueryRowCount: UInt64,
        requestTimeoutMilliseconds: UInt64
    ) throws(XcircuiteFlowCLIDatabaseServiceRequestError) {
        schemaVersion = Self.currentSchemaVersion
        self.targetMountID = targetMountID
        self.maximumSessionCount = maximumSessionCount
        self.maximumFrameByteCount = maximumFrameByteCount
        self.maximumMetadataByteCount = maximumMetadataByteCount
        self.maximumPayloadByteCount = maximumPayloadByteCount
        self.maximumQueryFrameByteCount = maximumQueryFrameByteCount
        self.maximumQueryMetadataByteCount = maximumQueryMetadataByteCount
        self.maximumQueryRowCount = maximumQueryRowCount
        self.requestTimeoutMilliseconds = requestTimeoutMilliseconds
        _ = try serviceConfiguration()
        _ = try remoteConfiguration()
    }

    public func serviceConfiguration()
        throws(XcircuiteFlowCLIDatabaseServiceRequestError)
        -> DesignDatabaseServiceConfiguration
    {
        do {
            return try DesignDatabaseServiceConfiguration(
                maximumSessionCount: maximumSessionCount
            )
        } catch {
            throw .invalidConfiguration(String(describing: error))
        }
    }

    public func remoteConfiguration()
        throws(XcircuiteFlowCLIDatabaseServiceRequestError)
        -> DesignDatabaseServiceRemoteConfiguration
    {
        guard let timeout = Int64(exactly: requestTimeoutMilliseconds) else {
            throw .invalidConfiguration(
                "The request timeout exceeds the supported Duration range."
            )
        }
        do {
            return try DesignDatabaseServiceRemoteConfiguration(
                wireCodecBudget: DesignDatabaseServiceWireCodecBudget(
                    maximumFrameByteCount: maximumFrameByteCount,
                    maximumMetadataByteCount: maximumMetadataByteCount,
                    maximumPayloadByteCount: maximumPayloadByteCount
                ),
                queryPageCodecBudget:
                    DesignDatabaseServiceQueryPageCodecBudget(
                        maximumFrameByteCount: maximumQueryFrameByteCount,
                        maximumMetadataByteCount:
                            maximumQueryMetadataByteCount,
                        maximumRowCount: maximumQueryRowCount
                    ),
                requestTimeout: .milliseconds(timeout)
            )
        } catch {
            throw .invalidConfiguration(String(describing: error))
        }
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case targetMountID
        case maximumSessionCount
        case maximumFrameByteCount
        case maximumMetadataByteCount
        case maximumPayloadByteCount
        case maximumQueryFrameByteCount
        case maximumQueryMetadataByteCount
        case maximumQueryRowCount
        case requestTimeoutMilliseconds
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decode(
            Int.self,
            forKey: .schemaVersion
        )
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription:
                    "Unsupported database service request schema version."
            )
        }
        do {
            try self.init(
                targetMountID: container.decode(
                    XcircuiteDatabaseMountID.self,
                    forKey: .targetMountID
                ),
                maximumSessionCount: container.decode(
                    UInt64.self,
                    forKey: .maximumSessionCount
                ),
                maximumFrameByteCount: container.decode(
                    UInt64.self,
                    forKey: .maximumFrameByteCount
                ),
                maximumMetadataByteCount: container.decode(
                    UInt64.self,
                    forKey: .maximumMetadataByteCount
                ),
                maximumPayloadByteCount: container.decode(
                    UInt64.self,
                    forKey: .maximumPayloadByteCount
                ),
                maximumQueryFrameByteCount: container.decode(
                    UInt64.self,
                    forKey: .maximumQueryFrameByteCount
                ),
                maximumQueryMetadataByteCount: container.decode(
                    UInt64.self,
                    forKey: .maximumQueryMetadataByteCount
                ),
                maximumQueryRowCount: container.decode(
                    UInt64.self,
                    forKey: .maximumQueryRowCount
                ),
                requestTimeoutMilliseconds: container.decode(
                    UInt64.self,
                    forKey: .requestTimeoutMilliseconds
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
