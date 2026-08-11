public enum XcircuiteCandidateVerificationInputOrderError:
    Error, Sendable, Hashable {
    case sourceNotBeforeConsumer(
        sourceStageID: String,
        consumerStageID: String
    )
}
