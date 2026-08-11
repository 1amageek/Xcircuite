import DesignDatabaseCore
import DesignFlowKernel

public struct XcircuiteDatabaseNumericRepairLoopIteration:
    Sendable,
    Hashable
{
    public let iterationIndex: Int
    public let childRunID: String
    public let childOperationID: DesignDatabaseOperationID
    public let sourceCandidate: XcircuiteParameterCandidate
    public let status: XcircuiteDatabaseNumericRepairLoopIterationStatus
    public let candidateResult: XcircuiteDatabaseNumericRepairCandidateResult
    public let verificationOutcome: XcircuiteCircuitCandidateVerificationOutcome?
    public let diagnostics: [FlowDiagnostic]

    public init(
        iterationIndex: Int,
        childRunID: String,
        childOperationID: DesignDatabaseOperationID,
        sourceCandidate: XcircuiteParameterCandidate,
        status: XcircuiteDatabaseNumericRepairLoopIterationStatus,
        candidateResult: XcircuiteDatabaseNumericRepairCandidateResult,
        verificationOutcome: XcircuiteCircuitCandidateVerificationOutcome?,
        diagnostics: [FlowDiagnostic]
    ) {
        self.iterationIndex = iterationIndex
        self.childRunID = childRunID
        self.childOperationID = childOperationID
        self.sourceCandidate = sourceCandidate
        self.status = status
        self.candidateResult = candidateResult
        self.verificationOutcome = verificationOutcome
        self.diagnostics = diagnostics
    }
}
