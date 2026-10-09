public enum ProfileExecutionFailurePhase: String, Sendable, Codable {
    case requestLoading
    case preparation
    case inputPersistence
    case preparationPersistence
    case consumptionMatching
    case claimPersistence
    case numericalExecution
    case outputValidation
    case outputPersistence
    case recordPersistence
    case integrityVerification
    case failurePersistence
}
