public enum XcircuiteCircuitCandidateVerificationOutcome:
    Sendable,
    Hashable
{
    case accepted(XcircuiteCircuitCandidateVerificationResult)
    case rejected(XcircuiteCircuitCandidateVerificationRejection)
}
