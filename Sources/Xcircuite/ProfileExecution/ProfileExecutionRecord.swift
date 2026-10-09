import CircuiteFoundation
import Foundation
import PDKCore

public struct ProfileExecutionRecord: Sendable, Hashable, Codable {
    public let schemaVersion: Int
    public let stageID: String
    public let requestReference: ArtifactReference
    public let preparation: ProfilePreparationObservation
    public let preparationReference: ArtifactReference
    public let claim: PDKExecutionConsumptionClaim
    public let claimReference: ArtifactReference
    public let bindingIdentity: ContentDigest
    public let resultReference: ArtifactReference
    public let completed: Bool
}
