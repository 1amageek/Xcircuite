import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation

/// Executes one authorized reference CAS and reconciles an unknown outcome
/// before persisting the exact promotion record.
public struct XcircuiteCandidatePromotionExecutor: Sendable {
    private let handle: any DesignDatabaseHandle
    private let ledger: any XcircuiteCandidatePromotionLedgerPersisting
    private let digester: any ContentDigesting
    private let maximumReconciliationCheckCount: UInt32

    public init(
        handle: any DesignDatabaseHandle,
        ledger: any XcircuiteCandidatePromotionLedgerPersisting,
        maximumReconciliationCheckCount: UInt32 = 3,
        digester: any ContentDigesting = SHA256ContentDigester()
    ) {
        self.handle = handle
        self.ledger = ledger
        self.maximumReconciliationCheckCount = max(
            maximumReconciliationCheckCount,
            1
        )
        self.digester = digester
    }

    public func promote(
        authorization: FlowCandidatePromotionAuthorization,
        decision: FlowCandidatePromotionDecision,
        request: FlowCandidatePromotionRequest,
        operationID: DesignDatabaseOperationID,
        currentTime: Date = Date()
    ) async throws(XcircuiteCandidatePromotionExecutorError)
        -> XcircuiteCandidatePromotionExecution {
        do {
            try FlowCandidatePromotionAuthorizationValidator().validate(
                authorization,
                decision: decision,
                request: request,
                at: currentTime
            )
        } catch let error as FlowCandidatePromotionAuthorizationValidationError {
            throw .authorizationInvalid(error)
        } catch {
            throw .authorizationInvalid(
                .authorizationDigestComputationFailed(String(describing: error))
            )
        }
        guard handle.databaseID == authorization.databaseID else {
            throw .database(
                .databaseIdentityMismatch(
                    expected: authorization.databaseID,
                    actual: handle.databaseID
                )
            )
        }
        try requireGrant(.promoteReference)
        try requireGrant(.inspectOwnOperationOutcome)

        let name: DesignReferenceName
        let requestDigest: ContentDigest
        do {
            name = try DesignReferenceName(
                rawValue: authorization.targetReferenceName
            )
            requestDigest = try DesignReferenceUpdateDigest.request(
                operationID: operationID,
                name: name,
                expectedGeneration: authorization.expectedGeneration,
                expectedRevision: authorization.expectedRevision,
                desiredRevision: authorization.desiredRevision,
                using: digester
            )
        } catch let error {
            throw .database(error)
        }

        let update = DesignReferenceUpdateRequest(
            operationID: operationID,
            name: name,
            expectedGeneration: authorization.expectedGeneration,
            expectedRevision: authorization.expectedRevision,
            desiredRevision: authorization.desiredRevision,
            requestDigest: requestDigest
        )
        let operation = DesignDatabaseOperationReference(
            databaseID: handle.databaseID,
            authorizationSubjectScopeID: handle.authorizationSubjectScopeID,
            operationID: operationID
        )
        let initialResult: DesignReferenceUpdateResult
        do {
            initialResult = try await handle.compareAndSetReference(update)
        } catch let error {
            throw .database(error)
        }
        try validate(
            initialResult,
            operation: operation,
            requestDigest: requestDigest,
            name: name,
            authorization: authorization
        )
        let reconciled = try await reconcileIfNeeded(
            initialResult,
            operation: operation,
            requestDigest: requestDigest,
            name: name,
            authorization: authorization
        )
        return try await persist(
            XcircuiteCandidatePromotionRecord(
                runID: decision.runID,
                authorization: authorization,
                operation: operation,
                requestDigest: requestDigest,
                initialResult: initialResult,
                status: reconciled.status,
                reconciliationCheckCount: reconciled.checks,
                recordedAt: currentTime
            )
        )
    }

    /// Reconciles a previously unknown CAS without reissuing the mutation.
    public func reconcile(
        authorization: FlowCandidatePromotionAuthorization,
        runID: String,
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest,
        currentTime: Date = Date()
    ) async throws(XcircuiteCandidatePromotionExecutorError)
        -> XcircuiteCandidatePromotionExecution {
        do {
            try validateAuthorizationIdentity(authorization)
        } catch let error as FlowCandidatePromotionAuthorizationValidationError {
            throw .authorizationInvalid(error)
        } catch {
            throw .authorizationInvalid(
                .authorizationDigestComputationFailed(String(describing: error))
            )
        }
        guard handle.databaseID == authorization.databaseID else {
            throw .database(
                .databaseIdentityMismatch(
                    expected: authorization.databaseID,
                    actual: handle.databaseID
                )
            )
        }
        guard operation.databaseID == authorization.databaseID else {
            throw .database(
                .crossDatabaseReference(
                    expected: authorization.databaseID,
                    actual: operation.databaseID
                )
            )
        }
        guard operation.authorizationSubjectScopeID
            == handle.authorizationSubjectScopeID else {
            throw .database(
                .unauthorized(
                    grant: .inspectOwnOperationOutcome,
                    subjectScopeID: handle.authorizationSubjectScopeID
                )
            )
        }
        try requireGrant(.inspectOwnOperationOutcome)

        let name: DesignReferenceName
        let expectedDigest: ContentDigest
        do {
            name = try DesignReferenceName(
                rawValue: authorization.targetReferenceName
            )
            expectedDigest = try DesignReferenceUpdateDigest.request(
                operationID: operation.operationID,
                name: name,
                expectedGeneration: authorization.expectedGeneration,
                expectedRevision: authorization.expectedRevision,
                desiredRevision: authorization.desiredRevision,
                using: digester
            )
        } catch let error {
            throw .database(error)
        }
        guard expectedDigest == requestDigest else {
            throw .database(
                .contentDigest(
                    "The promotion reconciliation digest does not match its authorization."
                )
            )
        }

        let initialResult = DesignReferenceUpdateResult.outcomeUnknown(
            DesignReferenceUpdateUnknown(
                operation: operation,
                requestDigest: requestDigest
            )
        )
        let reconciled = try await reconcileIfNeeded(
            initialResult,
            operation: operation,
            requestDigest: requestDigest,
            name: name,
            authorization: authorization
        )
        return try await persist(
            XcircuiteCandidatePromotionRecord(
                runID: runID,
                authorization: authorization,
                operation: operation,
                requestDigest: requestDigest,
                initialResult: initialResult,
                status: reconciled.status,
                reconciliationCheckCount: reconciled.checks,
                recordedAt: currentTime
            )
        )
    }

    private func reconcileIfNeeded(
        _ result: DesignReferenceUpdateResult,
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest,
        name: DesignReferenceName,
        authorization: FlowCandidatePromotionAuthorization
    ) async throws(XcircuiteCandidatePromotionExecutorError)
        -> (status: DesignReferenceUpdateStatus, checks: UInt32) {
        switch result {
        case .applied(let receipt):
            return (.applied(receipt), 0)
        case .rejected(let rejection):
            return (.rejected(rejection), 0)
        case .outcomeUnknown:
            break
        }

        var latestStatus = Self.status(for: result)
        var checks: UInt32 = 0
        while checks < maximumReconciliationCheckCount {
            checks += 1
            do {
                latestStatus = try await handle.referenceStatus(
                    operation: operation,
                    requestDigest: requestDigest
                )
            } catch let error {
                throw .database(error)
            }
            try validate(
                latestStatus,
                operation: operation,
                requestDigest: requestDigest,
                name: name,
                authorization: authorization
            )
            switch latestStatus {
            case .applied, .rejected:
                return (latestStatus, checks)
            case .outcomeUnknown:
                continue
            case .notRecorded:
                throw .reconciliationLostOperation(operation)
            }
        }
        return (latestStatus, checks)
    }

    private func persist(
        _ record: XcircuiteCandidatePromotionRecord
    ) async throws(XcircuiteCandidatePromotionExecutorError)
        -> XcircuiteCandidatePromotionExecution {
        do {
            let artifact = try await ledger.persistCandidatePromotion(record)
            return XcircuiteCandidatePromotionExecution(
                record: record,
                artifact: artifact
            )
        } catch {
            throw .ledgerPersistenceFailed(
                operation: record.operation,
                requestDigest: record.requestDigest,
                reason: String(describing: error)
            )
        }
    }

    private func requireGrant(
        _ grant: DesignDatabaseAuthorizationGrant
    ) throws(XcircuiteCandidatePromotionExecutorError) {
        guard handle.authorizationGrants.contains(grant) else {
            throw .database(
                .unauthorized(
                    grant: grant,
                    subjectScopeID: handle.authorizationSubjectScopeID
                )
            )
        }
    }

    private func validateAuthorizationIdentity(
        _ authorization: FlowCandidatePromotionAuthorization
    ) throws {
        let expected = try FlowCandidatePromotionAuthorizationDigest.make(
            authorizationID: authorization.authorizationID,
            decisionID: authorization.decisionID,
            decisionDigest: authorization.decisionDigest,
            databaseID: authorization.databaseID,
            targetReferenceName: authorization.targetReferenceName,
            expectedGeneration: authorization.expectedGeneration,
            expectedRevision: authorization.expectedRevision,
            desiredRevision: authorization.desiredRevision,
            semanticGraphDigest: authorization.semanticGraphDigest,
            evidenceBindingDigest: authorization.evidenceBindingDigest,
            issuedAt: authorization.issuedAt,
            expiresAt: authorization.expiresAt
        )
        guard expected == authorization.authorizationDigest else {
            throw FlowCandidatePromotionAuthorizationValidationError
                .authorizationDigestMismatch(
                    expected: expected,
                    actual: authorization.authorizationDigest
                )
        }
    }

    private func validate(
        _ result: DesignReferenceUpdateResult,
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest,
        name: DesignReferenceName,
        authorization: FlowCandidatePromotionAuthorization
    ) throws(XcircuiteCandidatePromotionExecutorError) {
        try validate(
            Self.status(for: result),
            operation: operation,
            requestDigest: requestDigest,
            name: name,
            authorization: authorization
        )
    }

    private func validate(
        _ status: DesignReferenceUpdateStatus,
        operation: DesignDatabaseOperationReference,
        requestDigest: ContentDigest,
        name: DesignReferenceName,
        authorization: FlowCandidatePromotionAuthorization
    ) throws(XcircuiteCandidatePromotionExecutorError) {
        switch status {
        case .applied(let receipt):
            guard authorization.expectedGeneration < UInt64.max,
                  receipt.operation == operation,
                  receipt.name == name,
                  receipt.previousRevision == authorization.expectedRevision,
                  receipt.currentRevision == authorization.desiredRevision,
                  receipt.generation == authorization.expectedGeneration + 1 else {
                throw .resultMismatch(
                    "The applied reference receipt does not match the authorized CAS."
                )
            }
            let expectedOutcomeDigest: ContentDigest
            do {
                expectedOutcomeDigest = try DesignReferenceUpdateDigest
                    .appliedOutcome(
                        operation: operation,
                        requestDigest: requestDigest,
                        name: name,
                        previousRevision: receipt.previousRevision,
                        currentRevision: receipt.currentRevision,
                        generation: receipt.generation,
                        using: digester
                    )
            } catch let error {
                throw .database(error)
            }
            guard receipt.outcomeDigest == expectedOutcomeDigest else {
                throw .resultMismatch(
                    "The applied reference receipt has a non-canonical outcome digest."
                )
            }
        case .rejected(let rejection):
            guard rejection.operation == operation,
                  rejection.name == name,
                  rejection.requestDigest == requestDigest else {
                throw .resultMismatch(
                    "The reference rejection does not match the authorized CAS."
                )
            }
            let expectedOutcomeDigest: ContentDigest
            do {
                expectedOutcomeDigest = try DesignReferenceUpdateDigest
                    .rejectedOutcome(
                        operation: operation,
                        requestDigest: requestDigest,
                        name: name,
                        reason: rejection.reason,
                        using: digester
                    )
            } catch let error {
                throw .database(error)
            }
            guard rejection.outcomeDigest == expectedOutcomeDigest else {
                throw .resultMismatch(
                    "The reference rejection has a non-canonical outcome digest."
                )
            }
        case .outcomeUnknown(let unknown):
            guard unknown.operation == operation,
                  unknown.requestDigest == requestDigest else {
                throw .resultMismatch(
                    "The unknown reference outcome does not match the authorized CAS."
                )
            }
        case .notRecorded:
            break
        }
    }

    private static func status(
        for result: DesignReferenceUpdateResult
    ) -> DesignReferenceUpdateStatus {
        switch result {
        case .applied(let receipt):
            return .applied(receipt)
        case .rejected(let rejection):
            return .rejected(rejection)
        case .outcomeUnknown(let unknown):
            return .outcomeUnknown(unknown)
        }
    }
}
