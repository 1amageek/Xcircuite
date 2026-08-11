import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore

public struct XcircuiteRevisionRetentionExecutor: Sendable {
    private let handle: any DesignDatabaseHandle
    private let maximumReconciliationCheckCount: UInt32

    public init(
        handle: any DesignDatabaseHandle,
        maximumReconciliationCheckCount: UInt32 = 3
    ) {
        self.handle = handle
        self.maximumReconciliationCheckCount = maximumReconciliationCheckCount
    }

    public func retain(
        _ request: DesignRevisionRetentionRequest
    ) async throws(XcircuiteRevisionRetentionExecutorError)
        -> XcircuiteRevisionRetentionExecution {
        try requireSubmissionGrants()
        let expectedOperation = operationReference(for: request.operationID)
        let initialSubmission: DesignRevisionRetentionSubmission
        do {
            initialSubmission = try await handle.retain(request)
        } catch let error {
            throw .database(error)
        }
        try validate(
            initialSubmission,
            expectedOperation: expectedOperation,
            requestDigest: request.requestDigest,
            claimID: request.claimID,
            revision: request.revision,
            state: .active
        )
        let reconciled = try await reconcileIfNeeded(
            initialSubmission,
            expectedOperation: expectedOperation,
            requestDigest: request.requestDigest,
            claimID: request.claimID,
            revision: request.revision,
            state: .active
        )
        return XcircuiteRevisionRetentionExecution(
            operationKind: .retain,
            initialSubmission: initialSubmission,
            status: reconciled.status,
            reconciliationCheckCount: reconciled.checks
        )
    }

    public func release(
        _ request: DesignRevisionRetentionReleaseRequest
    ) async throws(XcircuiteRevisionRetentionExecutorError)
        -> XcircuiteRevisionRetentionExecution {
        try requireSubmissionGrants()
        let expectedOperation = operationReference(for: request.operationID)
        let initialSubmission: DesignRevisionRetentionSubmission
        do {
            initialSubmission = try await handle.releaseRetention(request)
        } catch let error {
            throw .database(error)
        }
        try validate(
            initialSubmission,
            expectedOperation: expectedOperation,
            requestDigest: request.requestDigest,
            claimID: request.claimID,
            revision: request.expectedRevision,
            state: .released
        )
        let reconciled = try await reconcileIfNeeded(
            initialSubmission,
            expectedOperation: expectedOperation,
            requestDigest: request.requestDigest,
            claimID: request.claimID,
            revision: request.expectedRevision,
            state: .released
        )
        return XcircuiteRevisionRetentionExecution(
            operationKind: .release,
            initialSubmission: initialSubmission,
            status: reconciled.status,
            reconciliationCheckCount: reconciled.checks
        )
    }

    public func inspectStatus(
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) async throws(XcircuiteRevisionRetentionExecutorError)
        -> DesignRevisionRetentionStatus {
        try requireGrant(.inspectOwnOperationOutcome)
        guard operation.databaseID == handle.databaseID,
              operation.authorizationSubjectScopeID
                == handle.authorizationSubjectScopeID else {
            throw .resultMismatch(
                "The retention operation is outside the mounted subject scope."
            )
        }
        let status: DesignRevisionRetentionStatus
        do {
            status = try await handle.retentionStatus(
                operation: operation,
                requestDigest: requestDigest
            )
        } catch let error {
            throw .database(error)
        }
        try validateStatusIdentity(
            status,
            expectedOperation: operation,
            requestDigest: requestDigest
        )
        return status
    }

    private func reconcileIfNeeded(
        _ submission: DesignRevisionRetentionSubmission,
        expectedOperation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest,
        claimID: DesignRevisionRetentionID,
        revision: DesignRevisionReference,
        state: DesignRevisionRetentionState
    ) async throws(XcircuiteRevisionRetentionExecutorError) -> (
        status: DesignRevisionRetentionStatus,
        checks: UInt32
    ) {
        switch submission {
        case .applied(let receipt):
            return (.applied(receipt), 0)
        case .rejected(let rejection):
            return (.rejected(rejection), 0)
        case .outcomeUnknown:
            break
        }

        var latestStatus = Self.status(for: submission)
        var checks: UInt32 = 0
        while checks < maximumReconciliationCheckCount {
            checks += 1
            latestStatus = try await inspectStatus(
                operation: expectedOperation,
                requestDigest: requestDigest
            )
            switch latestStatus {
            case .applied(let receipt):
                try validate(
                    receipt,
                    expectedOperation: expectedOperation,
                    requestDigest: requestDigest,
                    claimID: claimID,
                    revision: revision,
                    state: state
                )
                return (latestStatus, checks)
            case .rejected:
                return (latestStatus, checks)
            case .inProgress, .outcomeUnknown:
                continue
            case .notRecorded:
                throw .reconciliationLostOperation(expectedOperation)
            }
        }
        return (latestStatus, checks)
    }

    private func validate(
        _ submission: DesignRevisionRetentionSubmission,
        expectedOperation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest,
        claimID: DesignRevisionRetentionID,
        revision: DesignRevisionReference,
        state: DesignRevisionRetentionState
    ) throws(XcircuiteRevisionRetentionExecutorError) {
        switch submission {
        case .applied(let receipt):
            try validate(
                receipt,
                expectedOperation: expectedOperation,
                requestDigest: requestDigest,
                claimID: claimID,
                revision: revision,
                state: state
            )
        case .rejected(let rejection):
            try validate(
                rejection,
                expectedOperation: expectedOperation,
                requestDigest: requestDigest
            )
        case .outcomeUnknown(let unknown):
            guard unknown.operation == expectedOperation,
                  unknown.requestDigest == requestDigest else {
                throw .resultMismatch(
                    "The unknown retention outcome does not match the request."
                )
            }
        }
    }

    private func validate(
        _ receipt: DesignRevisionRetentionReceipt,
        expectedOperation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest,
        claimID: DesignRevisionRetentionID,
        revision: DesignRevisionReference,
        state: DesignRevisionRetentionState
    ) throws(XcircuiteRevisionRetentionExecutorError) {
        let expectedOutcomeDigest: ContentDigest
        do {
            expectedOutcomeDigest = try DesignRevisionRetentionDigest
                .appliedOutcome(
                    operation: receipt.operation,
                    requestDigest: requestDigest,
                    claimID: receipt.claimID,
                    revision: receipt.revision,
                    generation: receipt.generation,
                    reachabilityGeneration: receipt.reachabilityGeneration,
                    state: receipt.state,
                    using: SHA256ContentDigester()
                )
        } catch let error {
            throw .database(error)
        }
        guard receipt.operation == expectedOperation,
              receipt.claimID == claimID,
              receipt.revision == revision,
              receipt.state == state,
              receipt.outcomeDigest == expectedOutcomeDigest else {
            throw .resultMismatch(
                "The retention receipt does not match the exact request."
            )
        }
    }

    private func validate(
        _ rejection: DesignRevisionRetentionRejection,
        expectedOperation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) throws(XcircuiteRevisionRetentionExecutorError) {
        let expectedOutcomeDigest: ContentDigest
        do {
            expectedOutcomeDigest = try DesignRevisionRetentionDigest
                .rejectedOutcome(
                    operation: rejection.operation,
                    requestDigest: rejection.requestDigest,
                    reason: rejection.reason,
                    using: SHA256ContentDigester()
                )
        } catch let error {
            throw .database(error)
        }
        guard rejection.operation == expectedOperation,
              rejection.requestDigest == requestDigest,
              rejection.outcomeDigest == expectedOutcomeDigest else {
            throw .resultMismatch(
                "The retention rejection does not match the exact request."
            )
        }
    }

    private func validateStatusIdentity(
        _ status: DesignRevisionRetentionStatus,
        expectedOperation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) throws(XcircuiteRevisionRetentionExecutorError) {
        switch status {
        case .applied(let receipt):
            try validateStatusReceiptIdentity(
                receipt,
                expectedOperation: expectedOperation,
                requestDigest: requestDigest
            )
        case .rejected(let rejection):
            try validate(
                rejection,
                expectedOperation: expectedOperation,
                requestDigest: requestDigest
            )
        case .outcomeUnknown(let unknown):
            guard unknown.operation == expectedOperation,
                  unknown.requestDigest == requestDigest else {
                throw .resultMismatch(
                    "The retention status belongs to another operation."
                )
            }
        case .inProgress, .notRecorded:
            break
        }
    }

    private func validateStatusReceiptIdentity(
        _ receipt: DesignRevisionRetentionReceipt,
        expectedOperation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest
    ) throws(XcircuiteRevisionRetentionExecutorError) {
        let expectedOutcomeDigest: ContentDigest
        do {
            expectedOutcomeDigest = try DesignRevisionRetentionDigest
                .appliedOutcome(
                    operation: receipt.operation,
                    requestDigest: requestDigest,
                    claimID: receipt.claimID,
                    revision: receipt.revision,
                    generation: receipt.generation,
                    reachabilityGeneration: receipt.reachabilityGeneration,
                    state: receipt.state,
                    using: SHA256ContentDigester()
                )
        } catch let error {
            throw .database(error)
        }
        guard receipt.operation == expectedOperation,
              receipt.outcomeDigest == expectedOutcomeDigest else {
            throw .resultMismatch(
                "The retention status receipt does not match the exact operation."
            )
        }
    }

    private func requireSubmissionGrants()
        throws(XcircuiteRevisionRetentionExecutorError) {
        try requireGrant(.retain)
        try requireGrant(.inspectOwnOperationOutcome)
    }

    private func requireGrant(
        _ grant: DesignDatabaseAuthorizationGrant
    ) throws(XcircuiteRevisionRetentionExecutorError) {
        guard handle.authorizationGrants.contains(grant) else {
            throw .missingAuthorizationGrant(grant)
        }
    }

    private func operationReference(
        for operationID: DesignDatabaseOperationID
    ) -> DesignDatabaseOperationReference {
        DesignDatabaseOperationReference(
            databaseID: handle.databaseID,
            authorizationSubjectScopeID: handle.authorizationSubjectScopeID,
            operationID: operationID
        )
    }

    private static func status(
        for submission: DesignRevisionRetentionSubmission
    ) -> DesignRevisionRetentionStatus {
        switch submission {
        case .applied(let receipt):
            .applied(receipt)
        case .rejected(let rejection):
            .rejected(rejection)
        case .outcomeUnknown(let unknown):
            .outcomeUnknown(unknown)
        }
    }
}
