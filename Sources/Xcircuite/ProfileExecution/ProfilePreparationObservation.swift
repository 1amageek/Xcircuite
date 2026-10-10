import CircuiteFoundation
import Foundation
import PDKCore
import STAEngine

public struct ProfilePreparationObservation: Sendable, Hashable, Codable {
    public struct InstanceConditions: Sendable, Hashable, Codable {
        public let instanceName: String
        public let modelName: String?
        public let temperatureCelsius: Double
        public let nominalTemperatureCelsius: Double
        public let temperatureOrigin: String
        public let nominalTemperatureOrigin: String
    }
    public let schemaVersion: Int
    public let domain: String
    public let algorithmIdentity: String
    public let implementationIdentities: [String]
    public let profileIdentity: ContentDigest
    public let projectionIdentity: ContentDigest
    public let inputs: [ArtifactReference]
    public let observation: PDKExecutionSourceObservation
    public let mappings: [PDKConsumedMapping]
    public let inheritedParameters: [[String: String]]
    public let actualSchedule: [Double]
    public let prescribedSupplies: [[Double]]
    public let instanceConditions: [InstanceConditions]
    public let characterization: [STACharacterizationObservation]
    public let libraryConsumption: [STALibraryConsumption]
    public let evaluationProvenance: ProfileEvaluationProvenance?
}
