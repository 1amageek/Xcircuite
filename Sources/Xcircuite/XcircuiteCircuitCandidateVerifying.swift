public protocol XcircuiteCircuitCandidateVerifying: Sendable {
    func verify(
        _ request: XcircuiteCircuitCandidateVerificationRequest
    ) async throws(XcircuiteCircuitCandidateVerificationError)
        -> XcircuiteCircuitCandidateVerificationOutcome
}
