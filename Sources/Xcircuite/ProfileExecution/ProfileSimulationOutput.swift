import CircuiteFoundation
import CoreSpice
import Foundation

public struct ProfileSimulationOutput: Sendable, Hashable, Codable {
    public struct ModelReceipt: Sendable, Hashable, Codable {
        public let instanceName: String
        public let deviceType: String
        public let modelName: String?
        public let modelDeclarationID: String?
        public let completedPointCount: Int
    }
    public let schemaVersion: Int
    public let executionInputIdentity: ContentDigest
    public let configurationIdentity: ContentDigest
    public let inputs: [ArtifactReference]
    public let schedule: [Double]
    public let pointCount: Int
    public let models: [ModelReceipt]
    public let statistics: TransientExecutionStatistics
    public let completed: Bool
}
