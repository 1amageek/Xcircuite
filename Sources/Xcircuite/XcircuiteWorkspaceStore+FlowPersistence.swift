import CircuiteFoundation
import CircuiteFoundationCrypto
import CircuiteFoundationFoundation
import DesignFlowKernel
import Foundation
import ReleaseCore
import ReleaseEngine
import ToolQualification

extension XcircuiteWorkspaceStore: FlowRunInfrastructure, FlowRunLedgerPersisting, FlowRunReviewLedgerLoading, FlowRunActionArtifactPersisting, FlowRunApprovalArtifactPersisting, ToolQualificationArtifactReading, ReleaseArtifactReading, ReleaseAuthorizationArtifactReading, ReleaseApprovalLedgerReading {
    public func verifyArtifact(
        _ binding: FlowArtifactBinding
    ) async -> ArtifactIntegrity {
        do {
            _ = try await loadArtifactContent(for: binding)
            return ArtifactIntegrity()
        } catch XcircuiteWorkspaceStoreError.missingArtifact(let path) {
            return ArtifactIntegrity(issues: [.missingFile(path)])
        } catch XcircuiteWorkspaceStoreError.artifactIntegrityFailed(_, let issues) {
            return ArtifactIntegrity(issues: issues)
        } catch {
            return ArtifactIntegrity(issues: [.unreadableFile(error.localizedDescription)])
        }
    }

    public func verifiedData(for reference: ArtifactReference) async throws -> Data {
        try await loadArtifactContent(for: requireUniqueBinding(for: reference))
    }

    public func verifiedData(for binding: FlowArtifactBinding) async throws -> Data {
        try await loadArtifactContent(for: binding)
    }

    public func verifiedData(for binding: ReleaseArtifactBinding) async throws -> Data {
        try await loadArtifactContent(for: flowBinding(from: binding))
    }

    public func data(for binding: ReleaseArtifactBinding) async throws -> Data {
        try await loadArtifactContent(for: flowBinding(from: binding))
    }

    public func loadRunLedger(runID: String) async throws -> FlowRunLedger {
        try loadRunLedgerMetadata(runID: runID)
    }

    public func loadRunLedgerForReview(runID: String) async throws -> FlowRunLedger {
        try loadRunLedgerMetadata(runID: runID)
    }

    /// Loads a run ledger and verifies every retained artifact against its
    /// recorded digest and byte count.
    ///
    /// Routine lifecycle updates use `loadRunLedger(runID:)` so an unrelated
    /// replaceable artifact cannot make metadata I/O observe a half-completed
    /// replacement. Resume, release, and explicit audit paths call this method
    /// when whole-run attestation is required.
    public func loadAttestedRunLedger(runID: String) async throws -> FlowRunLedger {
        try FlowIdentifierValidator().validate(runID, kind: .runID)
        do {
            guard fileManager.fileExists(atPath: workspaceRoot.path(percentEncoded: false)) else {
                throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: runID)
            }
            let lockURL = workspaceRoot.appending(path: ".workspace.lock")
            return try XcircuiteWorkspaceFileLock.withExclusiveLock(at: lockURL) {
                try transactionCoordinator.recoverPendingTransactions()
                let ledger = try JSONDecoder().decode(
                    FlowRunLedger.self,
                    from: readWorkspaceContent(
                        relativePath: ledgerRelativePath(for: runID)
                    )
                )
                guard ledger.runID == runID else {
                    throw FlowRunLedgerPersistenceError.runIdentifierMismatch(
                        requested: runID,
                        stored: ledger.runID
                    )
                }
                try validateLedgerProjection(ledger, requestedRunID: runID)
                try verifyRetainedArtifacts(in: ledger)
                try verifyDecisionProjections(for: ledger)
                return ledger
            }
        } catch let error as FlowRunLedgerPersistenceError {
            throw error
        } catch XcircuiteWorkspaceStoreError.missingArtifact {
            throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: runID)
        } catch XcircuiteWorkspaceStoreError.artifactIntegrityFailed(let path, let issues) {
            throw FlowRunLedgerPersistenceError.artifactIntegrityFailure(
                path: path,
                reason: issues.map { $0.code.rawValue }.joined(separator: ",")
            )
        } catch {
            throw FlowRunLedgerPersistenceError.storageFailed(error.localizedDescription)
        }
    }

    /// Loads run manifest metadata without attesting every retained artifact.
    ///
    /// Consumers must verify each artifact reference before reading its content.
    /// Use `loadAttestedRunLedger(runID:)` when full retained-artifact attestation is
    /// required, such as resume, approval, and release authorization.
    public func loadRunManifest(runID: String) throws -> FlowRunManifest {
        try loadRunLedgerMetadata(runID: runID).runManifest
    }

    /// Loads approval metadata without attesting unrelated retained artifacts.
    /// Approval consumers must verify any evidence references they use.
    public func loadRunApprovals(runID: String) throws -> [FlowApprovalRecord] {
        try loadRunLedgerMetadata(runID: runID).approvals
    }

    private func loadRunLedgerMetadata(runID: String) throws -> FlowRunLedger {
        try FlowIdentifierValidator().validate(runID, kind: .runID)
        do {
            guard fileManager.fileExists(atPath: workspaceRoot.path(percentEncoded: false)) else {
                throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: runID)
            }
            let lockURL = workspaceRoot.appending(path: ".workspace.lock")
            return try XcircuiteWorkspaceFileLock.withExclusiveLock(at: lockURL) {
                try transactionCoordinator.recoverPendingTransactions()
                let ledger = try JSONDecoder().decode(
                    FlowRunLedger.self,
                    from: readWorkspaceContent(relativePath: ledgerRelativePath(for: runID))
                )
                guard ledger.runID == runID else {
                    throw FlowRunLedgerPersistenceError.runIdentifierMismatch(
                        requested: runID,
                        stored: ledger.runID
                    )
                }
                try validateLedgerProjection(ledger, requestedRunID: runID)
                return ledger
            }
        } catch let error as FlowRunLedgerPersistenceError {
            throw error
        } catch XcircuiteWorkspaceStoreError.missingArtifact {
            throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: runID)
        } catch {
            throw FlowRunLedgerPersistenceError.storageFailed(error.localizedDescription)
        }
    }

    private func validateLedgerProjection(
        _ ledger: FlowRunLedger,
        requestedRunID: String
    ) throws {
        let manifestPath = runManifestRelativePath(for: requestedRunID)
        let manifestURL = try workspaceURL(relativePath: manifestPath)
        guard fileManager.fileExists(atPath: manifestURL.path(percentEncoded: false)) else {
            throw FlowRunLedgerPersistenceError.decodingFailed(
                "Canonical run manifest is missing for \(requestedRunID)."
            )
        }
        let manifest: FlowRunManifest
        do {
            manifest = try JSONDecoder().decode(
                FlowRunManifest.self,
                from: Data(contentsOf: manifestURL, options: [.mappedIfSafe])
            )
        } catch let error as FlowRunLedgerPersistenceError {
            throw error
        } catch {
            throw FlowRunLedgerPersistenceError.decodingFailed(error.localizedDescription)
        }
        try Self.validateLedgerProjection(
            ledger,
            requestedRunID: requestedRunID,
            manifest: manifest
        )
    }

    nonisolated static func validateLedgerProjection(
        _ ledger: FlowRunLedger,
        requestedRunID: String,
        manifest: FlowRunManifest
    ) throws {
        guard ledger.runID == requestedRunID else {
            throw FlowRunLedgerPersistenceError.runIdentifierMismatch(
                requested: requestedRunID,
                stored: ledger.runID
            )
        }
        guard ledger.runManifest.runID == ledger.runID else {
            throw FlowRunLedgerPersistenceError.runIdentifierMismatch(
                requested: ledger.runID,
                stored: ledger.runManifest.runID
            )
        }
        let ledgerArtifacts = Set(ledger.artifacts)
        let embeddedManifestArtifacts = Set(ledger.runManifest.artifacts)
        guard ledgerArtifacts == embeddedManifestArtifacts else {
            throw FlowRunLedgerPersistenceError.decodingFailed(
                "Run ledger and embedded manifest contain different artifact sets for \(requestedRunID)."
            )
        }
        guard manifest == ledger.runManifest else {
            throw FlowRunLedgerPersistenceError.decodingFailed(
                "Canonical and embedded run manifests differ for \(requestedRunID)."
            )
        }
        if ledger.runManifest.status.isTerminal {
            guard let evidence = ledger.evidence,
                  Set(evidence.artifacts) == Set(ledger.artifacts.map(\.reference)),
                  evidence.artifacts.count == ledger.artifacts.count else {
                throw FlowRunLedgerPersistenceError.invalidTerminalProjection(
                    runID: requestedRunID,
                    issue: .unexpectedDecisionProjectionMutation
                )
            }
        }
    }

    private func verifyRetainedArtifacts(in ledger: FlowRunLedger) throws {
        let retainedReferences = Set(ledger.artifacts.map(\.reference))
        let actionReferences = Set(
            ledger.actions.flatMap(\.inputs) + ledger.actions.flatMap(\.outputs)
        )
        guard actionReferences.isSubset(of: retainedReferences) else {
            let missing = actionReferences.subtracting(retainedReferences).first
            throw FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
                runID: ledger.runID,
                path: missing?.id.description ?? "unknown-artifact"
            )
        }
        for binding in ledger.artifacts {
            let integrity = try verifyBindingSynchronously(binding)
            guard integrity.isVerified else {
                throw FlowRunLedgerPersistenceError.artifactIntegrityFailure(
                    path: binding.path,
                    reason: integrity.issues.map { $0.code.rawValue }.joined(separator: ",")
                )
            }
        }
    }

    public func createRunLedger(_ ledger: FlowRunLedger) async throws -> FlowRunLedger {
        try await persistRunLedger(ledger, requireNew: true)
    }

    @discardableResult
    public func saveRunLedger(_ ledger: FlowRunLedger) async throws -> FlowRunLedger {
        try await persistRunLedger(ledger, requireNew: false)
    }

    public func admitRunInitialStart(
        _ ledger: FlowRunLedger,
        expectedRevision: Int
    ) async throws -> FlowRunLedger {
        try FlowIdentifierValidator().validate(ledger.runID, kind: .runID)
        guard fileManager.fileExists(atPath: workspaceRoot.path(percentEncoded: false)) else {
            throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: ledger.runID)
        }
        do {
            return try XcircuiteWorkspaceFileLock.withExclusiveLock(
                at: workspaceRoot.appending(path: ".workspace.lock")
            ) {
                try transactionCoordinator.recoverPendingTransactions()
                guard let current = try loadCurrentRunLedgerUnlocked(runID: ledger.runID) else {
                    throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: ledger.runID)
                }
                try FlowRunLedgerCoordinator.validateInitialStartAdmission(
                    ledger,
                    current: current,
                    expectedRevision: expectedRevision
                )
                try verifyRetainedArtifacts(in: current)
                try verifyDecisionProjections(for: current)
                return try persistRunLedgerUnlocked(ledger, current: current, requireNew: false)
            }
        } catch let error as FlowRunLedgerPersistenceError {
            throw error
        } catch {
            throw FlowRunLedgerPersistenceError.storageFailed(error.localizedDescription)
        }
    }

    public func admitRunResume(
        _ ledger: FlowRunLedger,
        expectedRevision: Int,
        expectedStatus: FlowRunStatus,
        expectedPlan: FlowArtifactBinding
    ) async throws -> FlowRunLedger {
        try FlowIdentifierValidator().validate(ledger.runID, kind: .runID)
        guard fileManager.fileExists(atPath: workspaceRoot.path(percentEncoded: false)) else {
            throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: ledger.runID)
        }
        do {
            return try XcircuiteWorkspaceFileLock.withExclusiveLock(
                at: workspaceRoot.appending(path: ".workspace.lock")
            ) {
                try transactionCoordinator.recoverPendingTransactions()
                guard let current = try loadCurrentRunLedgerUnlocked(runID: ledger.runID) else {
                    throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: ledger.runID)
                }
                try FlowRunLedgerCoordinator.validateResumeAdmission(
                    ledger,
                    current: current,
                    expectedRevision: expectedRevision,
                    expectedStatus: expectedStatus,
                    expectedPlan: expectedPlan
                )
                guard try expectedPlan.requireLocalRelativePath() == artifactRelativePath(
                    ".xcircuite/runs/\(ledger.runID)/plan.json"
                ) else {
                    throw FlowRunLedgerPersistenceError.protectedProjectionMutation(
                        runID: ledger.runID,
                        field: "plan"
                    )
                }
                try verifyRetainedArtifacts(in: current)
                try verifyDecisionProjections(for: current)
                let planData = try Data(contentsOf: rawProjectArtifactURL(
                    for: expectedPlan.requireLocalRelativePath()
                ))
                guard UInt64(planData.count) == expectedPlan.reference.byteCount,
                      try SHA256ContentDigester().digest(data: planData) == expectedPlan.reference.digest else {
                    throw FlowRunLedgerPersistenceError.artifactIntegrityFailure(
                        path: expectedPlan.path,
                        reason: "plan-content-mismatch"
                    )
                }
                let plan = try JSONDecoder().decode(FlowRunPlan.self, from: planData)
                guard plan == current.plan, plan == ledger.plan else {
                    throw FlowRunLedgerPersistenceError.protectedProjectionMutation(
                        runID: ledger.runID,
                        field: "plan"
                    )
                }
                return try persistRunLedgerUnlocked(ledger, current: current, requireNew: false)
            }
        } catch let error as FlowRunLedgerPersistenceError {
            throw error
        } catch {
            throw FlowRunLedgerPersistenceError.storageFailed(error.localizedDescription)
        }
    }

    private func persistRunLedger(
        _ ledger: FlowRunLedger,
        requireNew: Bool
    ) async throws -> FlowRunLedger {
        guard ledger.runManifest.runID == ledger.runID else {
            throw FlowRunLedgerPersistenceError.runIdentifierMismatch(
                requested: ledger.runID,
                stored: ledger.runManifest.runID
            )
        }
        try createWorkspace()
        try ensureWorkspaceDirectory(at: ".xcircuite/runs/\(ledger.runID)")
        return try XcircuiteWorkspaceFileLock.withExclusiveLock(
            at: workspaceRoot.appending(path: ".workspace.lock")
        ) {
            try transactionCoordinator.recoverPendingTransactions()
            return try persistRunLedgerUnlocked(
                ledger,
                current: loadCurrentRunLedgerUnlocked(runID: ledger.runID),
                requireNew: requireNew
            )
        }
    }

    private func loadCurrentRunLedgerUnlocked(runID: String) throws -> FlowRunLedger? {
        let ledgerURL = try workspaceURL(relativePath: ledgerRelativePath(for: runID))
        guard fileManager.fileExists(atPath: ledgerURL.path(percentEncoded: false)) else {
            return nil
        }
        do {
            let ledger = try JSONDecoder().decode(
                FlowRunLedger.self,
                from: Data(contentsOf: ledgerURL, options: [.mappedIfSafe])
            )
            try validateLedgerProjection(ledger, requestedRunID: runID)
            return ledger
        } catch let error as FlowRunLedgerPersistenceError {
            throw error
        } catch {
            throw FlowRunLedgerPersistenceError.decodingFailed(error.localizedDescription)
        }
    }

    /// The caller holds the workspace lock and has recovered pending transactions.
    private func persistRunLedgerUnlocked(
        _ ledger: FlowRunLedger,
        current: FlowRunLedger?,
        requireNew: Bool
    ) throws -> FlowRunLedger {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let path = ledgerRelativePath(for: ledger.runID)
        if requireNew, current != nil {
            throw FlowRunLedgerPersistenceError.runAlreadyExists(runID: ledger.runID)
        }
        if let current, current != ledger {
            let expectedRevision = current.runManifest.revision + 1
            guard ledger.runManifest.revision == expectedRevision else {
                throw FlowRunLedgerPersistenceError.concurrentUpdate(
                    runID: ledger.runID,
                    expectedRevision: expectedRevision,
                    actualRevision: ledger.runManifest.revision
                )
            }
        } else if current == nil, ledger.runManifest.revision != 0 {
            throw FlowRunLedgerPersistenceError.concurrentUpdate(
                runID: ledger.runID,
                expectedRevision: 0,
                actualRevision: ledger.runManifest.revision
            )
        }
        if let current {
            try validateRetainedArtifactLineage(
                current: current,
                proposed: ledger
            )
        }

        var storedLedger = ledger
        let projections = try prepareDecisionProjections(
            for: storedLedger,
            encoder: encoder
        )
        storedLedger.artifacts.sort(by: artifactBindingOrder)
        if let evidence = storedLedger.evidence {
            guard Set(evidence.artifacts) == Set(storedLedger.artifacts.map(\.reference)),
                  evidence.artifacts.count == storedLedger.artifacts.count else {
                throw FlowRunLedgerPersistenceError.invalidEvidenceProjection(
                    runID: storedLedger.runID,
                    issue: .evidenceArtifactInventoryMismatch
                )
            }
            let provenance = evidence.provenance
            let sortedInputs = provenance.inputs.sorted(by: artifactReferenceOrder)
            let sortedSupportingTools = provenance.supportingTools.sorted {
                ($0.kind.rawValue, $0.identifier, $0.version, $0.build ?? "")
                    < ($1.kind.rawValue, $1.identifier, $1.version, $1.build ?? "")
            }
            let normalizedProvenance = try ExecutionProvenance(
                producer: provenance.producer,
                supportingTools: sortedSupportingTools,
                inputs: sortedInputs,
                invocation: provenance.invocation,
                environment: provenance.environment,
                configurationDigest: provenance.configurationDigest,
                inputDesignRevision: provenance.inputDesignRevision,
                outputDesignRevision: provenance.outputDesignRevision,
                randomSeed: provenance.randomSeed,
                startedAt: provenance.startedAt,
                completedAt: provenance.completedAt
            )
            storedLedger.evidence = try EvidenceManifest.contentAddressed(
                schemaVersion: evidence.schemaVersion,
                provenance: normalizedProvenance,
                artifacts: storedLedger.artifacts.map(\.reference),
                digester: SHA256ContentDigester()
            )
        } else if storedLedger.runManifest.status.isTerminal {
            throw FlowRunLedgerPersistenceError.invalidTerminalProjection(
                runID: storedLedger.runID,
                issue: .evidenceArtifactInventoryMismatch
            )
        }
        storedLedger.runManifest = try FlowRunManifest(
            runID: storedLedger.runManifest.runID,
            status: storedLedger.runManifest.status,
            revision: storedLedger.runManifest.revision,
            actor: storedLedger.runManifest.actor,
            intent: storedLedger.runManifest.intent,
            parentRunID: storedLedger.runManifest.parentRunID,
            createdAt: storedLedger.runManifest.createdAt,
            updatedAt: storedLedger.runManifest.updatedAt,
            startedAt: storedLedger.runManifest.startedAt,
            finishedAt: storedLedger.runManifest.finishedAt,
            artifacts: storedLedger.artifacts
        )

        let actionIDs = storedLedger.actions.map(\.actionID)
        var seenActionIDs: Set<String> = []
        if let duplicate = actionIDs.first(where: {
            !seenActionIDs.insert($0).inserted
        }) {
            throw FlowRunLedgerPersistenceError.duplicateActionID(
                runID: storedLedger.runID,
                actionID: duplicate
            )
        }
        let retainedReferences = Set(storedLedger.artifacts.map(\.reference))
        if let unretained = storedLedger.actions
            .flatMap({ $0.inputs })
            .first(where: { !retainedReferences.contains($0) }) {
            throw FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
                runID: storedLedger.runID,
                path: unretained.id.description
            )
        }
        try verifyRetainedArtifacts(in: storedLedger)

        let currentArtifacts = Set(current?.artifacts ?? [])
        let referencesToVerify = storedLedger.artifacts.filter { reference in
            return storedLedger.runManifest.status.isTerminal
                || !currentArtifacts.contains(reference)
        }
        for binding in referencesToVerify {
            let integrity = try verifyBindingSynchronously(binding)
            guard integrity.isVerified else {
                throw FlowRunLedgerPersistenceError.artifactIntegrityFailure(
                    path: binding.path,
                    reason: integrity.issues.map { $0.code.rawValue }.joined(separator: ",")
                )
            }
        }
        let projectManifestOperation = try projectManifestOperation(
            registering: storedLedger.runID,
            encoder: encoder
        )
        let storedLedgerData = try encoder.encode(storedLedger)
        let persistedLedger = try JSONDecoder().decode(
            FlowRunLedger.self,
            from: storedLedgerData
        )
        let operations = projections.map(\.operation) + [
            XcircuiteWorkspaceTransaction.Operation(
                projectRelativePath: runManifestRelativePath(for: storedLedger.runID),
                content: try encoder.encode(storedLedger.runManifest)
            ),
            XcircuiteWorkspaceTransaction.Operation(
                projectRelativePath: path,
                content: storedLedgerData
            ),
            projectManifestOperation,
        ]
        try transactionCoordinator.commit(operations, fault: transactionFault)
        return persistedLedger
    }

    func appendRunActionAtomically(_ action: FlowRunActionRecord) throws -> FlowRunLedger {
        let runID = action.runID
        try FlowIdentifierValidator().validate(runID, kind: .runID)
        if let stageID = action.stageID {
            try FlowIdentifierValidator().validate(stageID, kind: .stageID)
        }
        try ensureWorkspace()
        let path = ledgerRelativePath(for: runID)
        let ledgerURL = try workspaceURL(relativePath: path)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        return try XcircuiteWorkspaceFileLock.withExclusiveLock(
            at: workspaceRoot.appending(path: ".workspace.lock")
        ) {
            try transactionCoordinator.recoverPendingTransactions()
            guard fileManager.fileExists(atPath: ledgerURL.path(percentEncoded: false)) else {
                throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: runID)
            }
            let data = try Data(contentsOf: ledgerURL, options: [.mappedIfSafe])
            var ledger: FlowRunLedger
            do {
                ledger = try JSONDecoder().decode(FlowRunLedger.self, from: data)
            } catch {
                throw FlowRunLedgerPersistenceError.decodingFailed(error.localizedDescription)
            }
            try validateLedgerProjection(ledger, requestedRunID: runID)
            try verifyRetainedArtifacts(in: ledger)
            try verifyDecisionProjections(for: ledger)
            let reduced = try FlowRunActionReducer().appending(action, to: ledger)
            if reduced == ledger {
                return ledger
            }
            ledger = reduced
            let previousManifest = ledger.runManifest
            ledger.runManifest = try FlowRunManifest(
                runID: previousManifest.runID,
                status: previousManifest.status,
                revision: previousManifest.revision + 1,
                actor: previousManifest.actor,
                intent: previousManifest.intent,
                parentRunID: previousManifest.parentRunID,
                createdAt: previousManifest.createdAt,
                updatedAt: max(Date(), previousManifest.updatedAt),
                startedAt: previousManifest.startedAt,
                finishedAt: previousManifest.finishedAt,
                artifacts: previousManifest.artifacts
            )

            let projections = try prepareDecisionProjections(for: ledger, encoder: encoder)
            let projectManifestOperation = try projectManifestOperation(
                registering: runID,
                encoder: encoder
            )
            let ledgerData = try encoder.encode(ledger)
            let operations = projections.map(\.operation) + [
                XcircuiteWorkspaceTransaction.Operation(
                    projectRelativePath: runManifestRelativePath(for: runID),
                    content: try encoder.encode(ledger.runManifest)
                ),
                XcircuiteWorkspaceTransaction.Operation(
                    projectRelativePath: path,
                    content: ledgerData
                ),
                projectManifestOperation,
            ]
            try transactionCoordinator.commit(operations, fault: transactionFault)
            return try JSONDecoder().decode(FlowRunLedger.self, from: ledgerData)
        }
    }

    /// Atomically replaces a mutable project artifact and appends the action
    /// that audits that exact change. Recovery always completes both writes,
    /// so the design source and run ledger cannot diverge after interruption.
    public func appendRunAction(
        _ action: FlowRunActionRecord,
        replacingProjectArtifactAt projectRelativePath: String,
        expectedContent: Data,
        replacementContent: Data
    ) async throws -> FlowRunLedger {
        let runID = action.runID
        try FlowIdentifierValidator().validate(runID, kind: .runID)
        if let stageID = action.stageID {
            try FlowIdentifierValidator().validate(stageID, kind: .stageID)
        }
        try XcircuiteWorkspaceLayout.validateProjectRelativePath(projectRelativePath)
        guard projectRelativePath.hasPrefix(".xcircuite/") == false else {
            throw XcircuiteWorkspaceStoreError.unsafeProjectPath(projectRelativePath)
        }
        let targetURL = try rawProjectArtifactURL(
            for: artifactRelativePath(projectRelativePath)
        )
        try ensureWorkspace()
        let ledgerPath = ledgerRelativePath(for: runID)
        let ledgerURL = try workspaceURL(relativePath: ledgerPath)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        return try XcircuiteWorkspaceFileLock.withExclusiveLock(
            at: workspaceRoot.appending(path: ".workspace.lock")
        ) {
            try transactionCoordinator.recoverPendingTransactions()
            guard fileManager.fileExists(atPath: ledgerURL.path(percentEncoded: false)) else {
                throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: runID)
            }
            guard fileManager.fileExists(atPath: targetURL.path(percentEncoded: false)) else {
                throw XcircuiteWorkspaceStoreError.missingArtifact(projectRelativePath)
            }
            let currentContent = try Data(contentsOf: targetURL, options: [.mappedIfSafe])
            let ledgerData = try Data(contentsOf: ledgerURL, options: [.mappedIfSafe])
            var ledger: FlowRunLedger
            do {
                ledger = try JSONDecoder().decode(FlowRunLedger.self, from: ledgerData)
            } catch {
                throw FlowRunLedgerPersistenceError.decodingFailed(error.localizedDescription)
            }
            try validateLedgerProjection(ledger, requestedRunID: runID)
            try verifyRetainedArtifacts(in: ledger)
            try verifyDecisionProjections(for: ledger)

            if let existing = ledger.actions.first(where: { $0.actionID == action.actionID }) {
                guard existing == action, currentContent == replacementContent else {
                    throw FlowRunLedgerPersistenceError.duplicateActionID(
                        runID: runID,
                        actionID: action.actionID
                    )
                }
                return ledger
            }
            guard currentContent == expectedContent else {
                throw XcircuiteWorkspaceStoreError.projectArtifactChanged(projectRelativePath)
            }
            ledger = try FlowRunActionReducer().appending(action, to: ledger)
            let previousManifest = ledger.runManifest
            ledger.runManifest = try FlowRunManifest(
                runID: previousManifest.runID,
                status: previousManifest.status,
                revision: previousManifest.revision + 1,
                actor: previousManifest.actor,
                intent: previousManifest.intent,
                parentRunID: previousManifest.parentRunID,
                createdAt: previousManifest.createdAt,
                updatedAt: max(Date(), previousManifest.updatedAt),
                startedAt: previousManifest.startedAt,
                finishedAt: previousManifest.finishedAt,
                artifacts: previousManifest.artifacts
            )

            let projections = try prepareDecisionProjections(for: ledger, encoder: encoder)
            let projectManifestOperation = try projectManifestOperation(
                registering: runID,
                encoder: encoder
            )
            let updatedLedgerData = try encoder.encode(ledger)
            let operations = projections.map(\.operation) + [
                XcircuiteWorkspaceTransaction.Operation(
                    projectRelativePath: projectRelativePath,
                    content: replacementContent
                ),
                XcircuiteWorkspaceTransaction.Operation(
                    projectRelativePath: runManifestRelativePath(for: runID),
                    content: try encoder.encode(ledger.runManifest)
                ),
                XcircuiteWorkspaceTransaction.Operation(
                    projectRelativePath: ledgerPath,
                    content: updatedLedgerData
                ),
                projectManifestOperation,
            ]
            try transactionCoordinator.commit(operations, fault: transactionFault)
            return try JSONDecoder().decode(FlowRunLedger.self, from: updatedLedgerData)
        }
    }

    public func appendActionArtifact(
        content: Data,
        logicalID: String,
        relativePath: ArtifactRelativePath,
        descriptor: ArtifactDescriptor,
        producer: ProducerIdentity?,
        action: FlowRunActionRecord
    ) async throws -> FlowRunLedger {
        let binding = try makeBinding(
            content: content,
            logicalID: logicalID,
            relativePath: relativePath,
            descriptor: descriptor,
            producer: producer
        )
        return try appendActionOwnedArtifact(
            content: content,
            binding: binding,
            approval: nil,
            action: action
        )
    }

    public func appendApprovalArtifact(
        content: Data,
        logicalID: String,
        relativePath: ArtifactRelativePath,
        descriptor: ArtifactDescriptor,
        producer: ProducerIdentity?,
        approval: FlowApprovalRecord,
        action: FlowRunActionRecord
    ) async throws -> FlowRunLedger {
        let binding = try makeBinding(
            content: content,
            logicalID: logicalID,
            relativePath: relativePath,
            descriptor: descriptor,
            producer: producer
        )
        return try appendActionOwnedArtifact(
            content: content,
            binding: binding,
            approval: approval,
            action: action
        )
    }

    public func reviseRejectedApprovalArtifact(
        content: Data,
        logicalID: String,
        relativePath: ArtifactRelativePath,
        descriptor: ArtifactDescriptor,
        producer: ProducerIdentity?,
        approval: FlowApprovalRecord,
        action: FlowRunActionRecord,
        expectedRevision: Int,
        previousApproval: FlowApprovalRecord
    ) async throws -> FlowRunLedger {
        let runID = approval.runID
        try FlowIdentifierValidator().validate(runID, kind: .runID)
        try FlowIdentifierValidator().validate(approval.stageID, kind: .stageID)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let binding = try makeBinding(content: content, logicalID: logicalID,
            relativePath: relativePath, descriptor: descriptor, producer: producer)
        let historyPath = "runs/\(runID)/approvals/history/\(approval.stageID)-\(binding.digest.hexadecimalValue).json"
        let expectedPath = ".xcircuite/" + historyPath
        let decisionKind: FlowRunReviewDecisionKind = approval.verdict == .waived ? .waiver : .approval
        let expectedAction = FlowRunActionRecord(actionID: binding.logicalID, runID: runID,
            stageID: approval.stageID, actor: .init(kind: approval.reviewerKind, identifier: approval.reviewer),
            actionKind: decisionKind.rawValue, status: .succeeded,
            inputs: [approval.evidence.plan.reference, approval.evidence.stageResult.reference],
            outputs: [binding.reference], context: .init(reviewDecision: .init(kind: decisionKind,
                decision: approval.verdict.rawValue, targetID: approval.stageID, targetPath: historyPath,
                reason: approval.note)), createdAt: approval.createdAt)
        guard content == (try encoder.encode(approval)), binding.path == expectedPath,
              binding.logicalID == "approval-\(approval.stageID)-\(binding.digest.hexadecimalValue)",
              binding.descriptor == ArtifactDescriptor(role: .output, kind: .report, format: .json),
              action == expectedAction else {
            throw FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(runID: runID, path: expectedPath)
        }
        guard fileManager.fileExists(atPath: workspaceRoot.path(percentEncoded: false)) else {
            throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: runID)
        }
        return try XcircuiteWorkspaceFileLock.withExclusiveLock(at: workspaceRoot.appending(path: ".workspace.lock")) {
            try transactionCoordinator.recoverPendingTransactions()
            guard var ledger = try loadCurrentRunLedgerUnlocked(runID: runID) else {
                throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: runID)
            }
            let reviewedData = try verifiedApprovalRevisionContent(previousApproval.evidence.stageResult)
            let reviewedResult = try JSONDecoder().decode(FlowStageResult.self, from: reviewedData)
            try FlowRejectedApprovalRevision.validate(approval: approval, previousApproval: previousApproval,
                current: ledger, expectedRevision: expectedRevision, reviewedResult: reviewedResult)
            try verifyRetainedArtifacts(in: ledger)
            try verifyDecisionProjections(for: ledger)
            let planData = try verifiedApprovalRevisionContent(previousApproval.evidence.plan)
            guard try JSONDecoder().decode(FlowRunPlan.self, from: planData) == ledger.plan else {
                throw FlowRunLedgerPersistenceError.protectedProjectionMutation(runID: runID, field: "plan")
            }
            let canonicalPath = ".xcircuite/runs/\(runID)/approvals/\(approval.stageID).json"
            let canonicalBindings = ledger.artifacts.filter { $0.path == canonicalPath }
            guard let previousBinding = canonicalBindings.first(where: {
                $0.logicalID == "approval-\(approval.stageID)"
            }), canonicalBindings.allSatisfy({
                $0.reference.id == previousBinding.reference.id && $0.producer == previousBinding.producer
            }) else {
                throw FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(runID: runID, path: canonicalPath)
            }
            let previousContent = try verifiedApprovalRevisionContent(previousBinding)
            guard previousContent == (try encoder.encode(previousApproval)) else {
                throw FlowRunLedgerPersistenceError.protectedProjectionMutation(runID: runID, field: "approval")
            }
            let previousHistoryPath = ".xcircuite/runs/\(runID)/approvals/history/\(approval.stageID)-\(previousBinding.digest.hexadecimalValue).json"
            for (path, bytes) in [(previousHistoryPath, previousContent), (expectedPath, content)] {
                let destination = try rawProjectArtifactURL(for: artifactRelativePath(path))
                if fileManager.fileExists(atPath: destination.path(percentEncoded: false)),
                   try Data(contentsOf: destination) != bytes {
                    throw XcircuiteWorkspaceStoreError.immutableArtifactConflict(path)
                }
            }
            guard !ledger.actions.contains(where: { $0.actionID == action.actionID }),
                  !ledger.artifacts.contains(where: { $0.logicalID == binding.logicalID }) else {
                throw FlowRunLedgerPersistenceError.duplicateActionID(runID: runID, actionID: action.actionID)
            }
            ledger.artifacts = try ledger.artifacts.map { retained in
                guard retained.path == canonicalPath else { return retained }
                return try FlowArtifactBinding(logicalID: retained.logicalID, reference: retained.reference,
                    availability: .local(artifactID: retained.reference.id, rootID: artifactRootID,
                        relativePath: artifactRelativePath(previousHistoryPath)), producer: retained.producer)
            }
            ledger.artifacts.append(binding)
            ledger.artifacts.sort(by: artifactBindingOrder)
            guard let index = ledger.approvals.firstIndex(of: previousApproval) else {
                throw FlowRunLedgerPersistenceError.protectedProjectionMutation(runID: runID, field: "approval")
            }
            ledger.approvals[index] = approval
            ledger.actions.append(action)
            let currentManifest = ledger.runManifest
            let (revision, overflow) = currentManifest.revision.addingReportingOverflow(1)
            guard !overflow else { throw FlowRunLedgerPersistenceError.storageFailed("Run revision exhausted.") }
            ledger.runManifest = try FlowRunManifest(runID: currentManifest.runID, status: currentManifest.status,
                revision: revision, actor: currentManifest.actor, intent: currentManifest.intent,
                parentRunID: currentManifest.parentRunID, createdAt: currentManifest.createdAt,
                updatedAt: max(Date(), currentManifest.updatedAt), startedAt: currentManifest.startedAt,
                finishedAt: currentManifest.finishedAt, artifacts: ledger.artifacts)
            try refreshTerminalEvidenceProjection(in: &ledger)
            let data = try encoder.encode(ledger)
            let operations = [
                XcircuiteWorkspaceTransaction.Operation(projectRelativePath: previousHistoryPath, content: previousContent),
                XcircuiteWorkspaceTransaction.Operation(projectRelativePath: expectedPath, content: content),
            ] + (try prepareDecisionProjections(for: ledger, encoder: encoder)).map(\.operation) + [
                XcircuiteWorkspaceTransaction.Operation(projectRelativePath: runManifestRelativePath(for: runID),
                    content: try encoder.encode(ledger.runManifest)),
                XcircuiteWorkspaceTransaction.Operation(projectRelativePath: ledgerRelativePath(for: runID), content: data),
                try projectManifestOperation(registering: runID, encoder: encoder),
            ]
            try transactionCoordinator.commit(operations, fault: transactionFault)
            return try JSONDecoder().decode(FlowRunLedger.self, from: data)
        }
    }

    private func verifiedApprovalRevisionContent(_ binding: FlowArtifactBinding) throws -> Data {
        guard try binding.requireLocalRootID() == artifactRootID else {
            throw XcircuiteWorkspaceStoreError.invalidArtifactLocation(binding.availabilityDescription)
        }
        let data = try Data(contentsOf: rawProjectArtifactURL(for: binding.requireLocalRelativePath()))
        guard UInt64(data.count) == binding.byteCount,
              try SHA256ContentDigester().digest(data: data) == binding.digest else {
            throw FlowRunLedgerPersistenceError.artifactIntegrityFailure(path: binding.path, reason: "approval-revision-content-mismatch")
        }
        return data
    }

    public func appendActionArtifacts(
        _ artifacts: [XcircuitePreparedArtifact],
        action: FlowRunActionRecord,
        retentionRole: XcircuiteActionArtifactRetentionRole = .producedOutputs,
        replacingProjectArtifactAt projectArtifactPath: String? = nil,
        expectedContent: Data? = nil,
        replacementContent: Data? = nil
    ) async throws -> FlowRunLedger {
        try await appendActionArtifacts(
            artifacts,
            action: action,
            expectedRevision: nil,
            retentionRole: retentionRole,
            replacingProjectArtifactAt: projectArtifactPath,
            expectedContent: expectedContent,
            replacementContent: replacementContent
        )
    }

    func appendActionArtifacts(
        _ artifacts: [XcircuitePreparedArtifact],
        action: FlowRunActionRecord,
        expectedRevision: Int?,
        retentionRole: XcircuiteActionArtifactRetentionRole = .producedOutputs,
        replacingProjectArtifactAt projectArtifactPath: String? = nil,
        expectedContent: Data? = nil,
        replacementContent: Data? = nil
    ) async throws -> FlowRunLedger {
        let runID = action.runID
        try FlowIdentifierValidator().validate(runID, kind: .runID)
        if let stageID = action.stageID {
            try FlowIdentifierValidator().validate(stageID, kind: .stageID)
        }
        guard !artifacts.isEmpty else {
            throw FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
                runID: runID,
                path: ".xcircuite/runs/\(runID)/planning"
            )
        }
        let replacement: (
            path: String,
            expectedContent: Data,
            replacementContent: Data,
            destination: URL
        )?
        switch (projectArtifactPath, expectedContent, replacementContent) {
        case (nil, nil, nil):
            replacement = nil
        case let (.some(path), .some(expected), .some(updated)):
            try XcircuiteWorkspaceLayout.validateProjectRelativePath(path)
            guard !path.hasPrefix(".xcircuite/") else {
                throw XcircuiteWorkspaceStoreError.unsafeProjectPath(path)
            }
            replacement = (
                path: path,
                expectedContent: expected,
                replacementContent: updated,
                destination: try rawProjectArtifactURL(
                    for: artifactRelativePath(path)
                )
            )
        default:
            throw FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
                runID: runID,
                path: projectArtifactPath ?? ".xcircuite/runs/\(runID)"
            )
        }

        var normalized: [(artifact: XcircuitePreparedArtifact, path: String, destination: URL)] = []
        var paths = Set<String>()
        var references = Set<ArtifactReference>()
        let prefix = ".xcircuite/runs/\(runID)/planning/"
        for artifact in artifacts {
            let path = try projectRelativePath(for: artifact.binding)
            let expectedBinding = try makeBinding(
                content: artifact.content,
                logicalID: artifact.binding.logicalID,
                relativePath: artifact.binding.requireLocalRelativePath(),
                descriptor: artifact.binding.descriptor,
                producer: artifact.binding.producer
            )
            let runPrefix = ".xcircuite/runs/\(runID)/"
            let relativePath = path.hasPrefix(runPrefix)
                ? String(path.dropFirst(runPrefix.count))
                : ""
            let isActionOwnedPath = relativePath.hasPrefix("planning/")
                || relativePath.hasPrefix("review/")
                || relativePath.hasPrefix("actions/")
                || relativePath.hasPrefix("release/")
                || relativePath.hasPrefix("qualification/")
                || relativePath.hasPrefix("loop/")
                || relativePath.hasPrefix("lineage/")
                || relativePath.hasPrefix("reports/")
                || relativePath.hasPrefix("design-diffs/")
            let isRetainedByAction = switch retentionRole {
            case .producedOutputs:
                artifact.binding.role == .output
                    && action.outputs.contains(artifact.reference)
            case .capturedInputs:
                action.inputs.contains(artifact.reference)
            }
            guard isActionOwnedPath,
                  expectedBinding == artifact.binding,
                  isRetainedByAction,
                  paths.insert(path).inserted,
                  references.insert(artifact.reference).inserted else {
                throw FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
                    runID: runID,
                    path: path
                )
            }
            normalized.append((
                artifact: artifact,
                path: path,
                destination: try rawProjectArtifactURL(
                    for: artifact.binding.requireLocalRelativePath()
                )
            ))
        }

        try ensureWorkspace()
        let ledgerPath = ledgerRelativePath(for: runID)
        let ledgerURL = try workspaceURL(relativePath: ledgerPath)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let lockURL = workspaceRoot.appending(path: ".workspace.lock")
        return try XcircuiteWorkspaceFileLock.withExclusiveLock(at: lockURL) {
            try transactionCoordinator.recoverPendingTransactions()
            guard fileManager.fileExists(atPath: ledgerURL.path(percentEncoded: false)) else {
                throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: runID)
            }
            var ledger: FlowRunLedger
            do {
                ledger = try JSONDecoder().decode(
                    FlowRunLedger.self,
                    from: Data(contentsOf: ledgerURL, options: [.mappedIfSafe])
                )
            } catch {
                throw FlowRunLedgerPersistenceError.decodingFailed(error.localizedDescription)
            }
            try validateLedgerProjection(ledger, requestedRunID: runID)
            if let expectedRevision, ledger.runManifest.revision != expectedRevision {
                throw FlowRunLedgerPersistenceError.concurrentUpdate(
                    runID: runID,
                    expectedRevision: expectedRevision,
                    actualRevision: ledger.runManifest.revision
                )
            }
            try verifyRetainedArtifacts(in: ledger)
            try verifyDecisionProjections(for: ledger)

            if let existingAction = ledger.actions.first(where: { $0.actionID == action.actionID }) {
                guard existingAction == action else {
                    throw FlowRunLedgerPersistenceError.duplicateActionID(
                        runID: runID,
                        actionID: action.actionID
                    )
                }
                for item in normalized {
                    guard fileManager.fileExists(
                        atPath: item.destination.path(percentEncoded: false)
                    ),
                    try Data(
                        contentsOf: item.destination,
                        options: [.mappedIfSafe]
                    ) == item.artifact.content else {
                        throw FlowRunLedgerPersistenceError.duplicateActionID(
                            runID: runID,
                            actionID: action.actionID
                        )
                    }
                }
                if let replacement {
                    guard fileManager.fileExists(
                        atPath: replacement.destination.path(percentEncoded: false)
                    ),
                    try Data(
                        contentsOf: replacement.destination,
                        options: [.mappedIfSafe]
                    ) == replacement.replacementContent else {
                        throw FlowRunLedgerPersistenceError.duplicateActionID(
                            runID: runID,
                            actionID: action.actionID
                        )
                    }
                }
                return ledger
            }

            let knownArtifacts = Set(
                ledger.artifacts.map(\.reference) + ledger.actions.flatMap(\.outputs)
            )
            let inputsAreRetained: Bool
            let outputsAreRetained: Bool
            switch retentionRole {
            case .producedOutputs:
                inputsAreRetained = action.inputs.allSatisfy(
                    knownArtifacts.contains
                )
                outputsAreRetained = action.outputs.allSatisfy {
                    references.contains($0) || knownArtifacts.contains($0)
                }
            case .capturedInputs:
                inputsAreRetained = action.inputs.allSatisfy {
                    references.contains($0) || knownArtifacts.contains($0)
                }
                outputsAreRetained = action.outputs.allSatisfy(
                    knownArtifacts.contains
                )
            }
            guard inputsAreRetained, outputsAreRetained else {
                throw FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
                    runID: runID,
                    path: prefix
                )
            }
            for item in normalized where fileManager.fileExists(
                atPath: item.destination.path(percentEncoded: false)
            ) {
                let existing = try Data(
                    contentsOf: item.destination,
                    options: [.mappedIfSafe]
                )
                guard existing == item.artifact.content else {
                    throw XcircuiteWorkspaceStoreError.immutableArtifactConflict(
                        item.path
                    )
                }
            }
            if let replacement {
                guard fileManager.fileExists(
                    atPath: replacement.destination.path(percentEncoded: false)
                ) else {
                    throw XcircuiteWorkspaceStoreError.missingArtifact(replacement.path)
                }
                let currentContent = try Data(
                    contentsOf: replacement.destination,
                    options: [.mappedIfSafe]
                )
                guard currentContent == replacement.expectedContent else {
                    throw XcircuiteWorkspaceStoreError.projectArtifactChanged(
                        replacement.path
                    )
                }
            }

            ledger.actions.append(action)
            for item in normalized {
                ledger.artifacts.removeAll {
                    sameMaterialization($0.availability, item.artifact.binding.availability)
                }
                ledger.artifacts.append(item.artifact.binding)
            }
            ledger.artifacts.sort(by: artifactBindingOrder)
            if let selection = try FlowRunSuggestedActionSelection(record: action) {
                ledger.suggestedActionSelections.append(selection)
            }
            let currentManifest = ledger.runManifest
            ledger.runManifest = try FlowRunManifest(
                runID: currentManifest.runID,
                status: currentManifest.status,
                revision: currentManifest.revision + 1,
                actor: currentManifest.actor,
                intent: currentManifest.intent,
                parentRunID: currentManifest.parentRunID,
                createdAt: currentManifest.createdAt,
                updatedAt: max(Date(), currentManifest.updatedAt),
                startedAt: currentManifest.startedAt,
                finishedAt: currentManifest.finishedAt,
                artifacts: ledger.artifacts
            )
            guard Set(ledger.artifacts) == Set(ledger.runManifest.artifacts) else {
                throw FlowRunLedgerPersistenceError.decodingFailed(
                    "Run ledger and updated manifest contain different artifact sets for \(runID)."
                )
            }
            try refreshTerminalEvidenceProjection(in: &ledger)

            let projections = try prepareDecisionProjections(
                for: ledger,
                encoder: encoder
            )
            let projectionOperations = projections
                .map(\.operation)
                .filter { !paths.contains($0.projectRelativePath) }
            let artifactOperations = normalized
                .sorted { $0.path < $1.path }
                .map {
                    XcircuiteWorkspaceTransaction.Operation(
                        projectRelativePath: $0.path,
                        content: $0.artifact.content
                    )
                }
            let replacementOperations = replacement.map {
                [
                    XcircuiteWorkspaceTransaction.Operation(
                        projectRelativePath: $0.path,
                        content: $0.replacementContent
                    ),
                ]
            } ?? []
            let ledgerData = try encoder.encode(ledger)
            let operations = artifactOperations + replacementOperations + projectionOperations + [
                XcircuiteWorkspaceTransaction.Operation(
                    projectRelativePath: runManifestRelativePath(for: runID),
                    content: try encoder.encode(ledger.runManifest)
                ),
                XcircuiteWorkspaceTransaction.Operation(
                    projectRelativePath: ledgerPath,
                    content: ledgerData
                ),
                try projectManifestOperation(registering: runID, encoder: encoder),
            ]
            try transactionCoordinator.commit(operations, fault: transactionFault)
            return try JSONDecoder().decode(FlowRunLedger.self, from: ledgerData)
        }
    }

    private func appendActionOwnedArtifact(
        content: Data,
        binding: FlowArtifactBinding,
        approval: FlowApprovalRecord?,
        action: FlowRunActionRecord
    ) throws -> FlowRunLedger {
        let runID = action.runID
        try FlowIdentifierValidator().validate(runID, kind: .runID)
        if let stageID = action.stageID {
            try FlowIdentifierValidator().validate(stageID, kind: .stageID)
        }
        guard approval?.runID == nil || approval?.runID == runID else {
            throw FlowRunLedgerPersistenceError.runIdentifierMismatch(
                requested: runID,
                stored: approval?.runID ?? ""
            )
        }
        let path = try projectRelativePath(for: binding)
        let prefix = ".xcircuite/runs/\(runID)/"
        guard path.hasPrefix(prefix),
              binding.role == .output else {
            throw FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
                runID: runID,
                path: path
            )
        }
        let relativePath = String(path.dropFirst(prefix.count))
        let isActionOwnedPath = relativePath.hasPrefix("approvals/")
            || relativePath.hasPrefix("review/")
            || relativePath.hasPrefix("actions/")
            || relativePath.hasPrefix("release/")
            || relativePath.hasPrefix("qualification/")
            || relativePath.hasPrefix("loop/")
            || relativePath.hasPrefix("lineage/")
            || relativePath.hasPrefix("reports/")
        guard isActionOwnedPath else {
            throw FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
                runID: runID,
                path: path
            )
        }
        let expectedBinding = try makeBinding(
            content: content,
            logicalID: binding.logicalID,
            relativePath: binding.requireLocalRelativePath(),
            descriptor: binding.descriptor,
            producer: binding.producer
        )
        guard expectedBinding == binding,
              action.outputs.contains(binding.reference) else {
            throw FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
                runID: runID,
                path: path
            )
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let approval {
            let canonicalApprovalPath = ".xcircuite/runs/\(runID)/approvals/\(approval.stageID).json"
            let canonicalApprovalContent = try encoder.encode(approval)
            let reviewedEvidence = Set([
                approval.evidence.plan.reference,
                approval.evidence.stageResult.reference,
            ])
            guard action.stageID == approval.stageID,
                  path == canonicalApprovalPath,
                  binding.logicalID == "approval-\(approval.stageID)",
                  binding.kind == .report,
                  binding.format == .json,
                  reviewedEvidence.isSubset(of: Set(action.inputs)),
                  content == canonicalApprovalContent else {
                throw FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
                    runID: runID,
                    path: path
                )
            }
        } else if relativePath.hasPrefix("approvals/") {
            throw FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
                runID: runID,
                path: path
            )
        }

        try ensureWorkspace()
        let ledgerPath = ledgerRelativePath(for: runID)
        let ledgerURL = try workspaceURL(relativePath: ledgerPath)
        let destination = try rawProjectArtifactURL(
            for: binding.requireLocalRelativePath()
        )
        let lockURL = workspaceRoot.appending(path: ".workspace.lock")
        return try XcircuiteWorkspaceFileLock.withExclusiveLock(at: lockURL) {
            try transactionCoordinator.recoverPendingTransactions()
            guard fileManager.fileExists(atPath: ledgerURL.path(percentEncoded: false)) else {
                throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: runID)
            }
            var ledger: FlowRunLedger
            do {
                ledger = try JSONDecoder().decode(
                    FlowRunLedger.self,
                    from: Data(contentsOf: ledgerURL, options: [.mappedIfSafe])
                )
            } catch {
                throw FlowRunLedgerPersistenceError.decodingFailed(error.localizedDescription)
            }
            try validateLedgerProjection(ledger, requestedRunID: runID)
            try verifyRetainedArtifacts(in: ledger)
            try verifyDecisionProjections(for: ledger)

            if let existingAction = ledger.actions.first(where: { $0.actionID == action.actionID }) {
                let approvalMatches = approval.map { ledger.approvals.contains($0) } ?? true
                guard existingAction == action,
                      approvalMatches,
                      fileManager.fileExists(atPath: destination.path(percentEncoded: false)),
                      try Data(contentsOf: destination, options: [.mappedIfSafe]) == content else {
                    throw FlowRunLedgerPersistenceError.duplicateActionID(
                        runID: runID,
                        actionID: action.actionID
                    )
                }
                return ledger
            }
            if let approval,
               ledger.approvals.contains(where: { $0.stageID == approval.stageID }) {
                throw FlowRunLedgerPersistenceError.duplicateApprovalID(
                    runID: runID,
                    approvalID: approval.stageID
                )
            }
            if fileManager.fileExists(atPath: destination.path(percentEncoded: false)) {
                let existing = try Data(contentsOf: destination, options: [.mappedIfSafe])
                guard existing == content else {
                    throw XcircuiteWorkspaceStoreError.immutableArtifactConflict(path)
                }
            }
            let knownArtifacts = Set(
                ledger.artifacts.map(\.reference) + ledger.actions.flatMap { $0.outputs }
            )
            guard action.inputs.allSatisfy(knownArtifacts.contains),
                  action.outputs.allSatisfy({
                      $0 == binding.reference || knownArtifacts.contains($0)
                  }) else {
                throw FlowRunLedgerPersistenceError.actionArtifactBindingMismatch(
                    runID: runID,
                    path: path
                )
            }

            ledger.actions.append(action)
            if let selection = try FlowRunSuggestedActionSelection(record: action) {
                ledger.suggestedActionSelections.append(selection)
            }
            if let approval {
                ledger.approvals.append(approval)
            }
            ledger.artifacts.removeAll {
                sameMaterialization($0.availability, binding.availability)
            }
            ledger.artifacts.append(binding)
            ledger.artifacts.sort(by: artifactBindingOrder)
            let currentManifest = ledger.runManifest
            ledger.runManifest = try FlowRunManifest(
                runID: currentManifest.runID,
                status: currentManifest.status,
                revision: currentManifest.revision + 1,
                actor: currentManifest.actor,
                intent: currentManifest.intent,
                parentRunID: currentManifest.parentRunID,
                createdAt: currentManifest.createdAt,
                updatedAt: max(Date(), currentManifest.updatedAt),
                startedAt: currentManifest.startedAt,
                finishedAt: currentManifest.finishedAt,
                artifacts: ledger.artifacts
            )
            guard Set(ledger.artifacts) == Set(ledger.runManifest.artifacts) else {
                throw FlowRunLedgerPersistenceError.decodingFailed(
                    "Run ledger and updated manifest contain different artifact sets for \(runID)."
                )
            }
            try refreshTerminalEvidenceProjection(in: &ledger)

            let projections = try prepareDecisionProjections(for: ledger, encoder: encoder)
            let projectionOperations = projections
                .map(\.operation)
                .filter { $0.projectRelativePath != path }
            let ledgerData = try encoder.encode(ledger)
            let operations = [
                XcircuiteWorkspaceTransaction.Operation(
                    projectRelativePath: path,
                    content: content
                ),
            ] + projectionOperations + [
                XcircuiteWorkspaceTransaction.Operation(
                    projectRelativePath: runManifestRelativePath(for: runID),
                    content: try encoder.encode(ledger.runManifest)
                ),
                XcircuiteWorkspaceTransaction.Operation(
                    projectRelativePath: ledgerPath,
                    content: ledgerData
                ),
                try projectManifestOperation(registering: runID, encoder: encoder),
            ]
            try transactionCoordinator.commit(operations, fault: transactionFault)
            return try JSONDecoder().decode(FlowRunLedger.self, from: ledgerData)
        }
    }

    /// Makes every persisted run discoverable from the canonical project
    /// manifest. The update shares the ledger writer lock so concurrent stores
    /// cannot lose run registrations while appending independent runs.
    private func projectManifestOperation(
        registering runID: String,
        encoder: JSONEncoder
    ) throws -> XcircuiteWorkspaceTransaction.Operation {
        let projectManifestURL = XcircuiteWorkspaceLayout(projectRoot: projectRoot).manifestURL
        let data = try Data(contentsOf: projectManifestURL, options: [.mappedIfSafe])
        var projectManifest: XcircuiteProjectManifest
        do {
            projectManifest = try JSONDecoder().decode(XcircuiteProjectManifest.self, from: data)
        } catch {
            throw XcircuiteWorkspaceStoreError.decodeFailed(error.localizedDescription)
        }

        let reference = FlowRunReference(
            runID: runID,
            manifestPath: XcircuiteProjectManifest.runManifestPath(for: runID)
        )
        projectManifest.runs.removeAll { $0.runID == runID }
        projectManifest.runs.append(reference)
        projectManifest.runs.sort { $0.runID < $1.runID }
        try projectManifest.validate()
        return XcircuiteWorkspaceTransaction.Operation(
            projectRelativePath: ".xcircuite/\(XcircuiteWorkspaceLayout.manifestFileName)",
            content: try encoder.encode(projectManifest)
        )
    }

    private func prepareDecisionProjections(
        for ledger: FlowRunLedger,
        encoder: JSONEncoder
    ) throws -> [(binding: FlowArtifactBinding, operation: XcircuiteWorkspaceTransaction.Operation)] {
        var projections: [(binding: FlowArtifactBinding, operation: XcircuiteWorkspaceTransaction.Operation)] = []
        for approval in ledger.approvals {
            try FlowIdentifierValidator().validate(approval.stageID, kind: .stageID)
            let data = try encoder.encode(approval)
            let path = ".xcircuite/runs/\(ledger.runID)/approvals/\(approval.stageID).json"
            projections.append(try prepareLedgerProjection(
                data,
                id: "approval-\(approval.stageID)",
                path: path,
                format: .json
            ))
        }
        if !ledger.actions.isEmpty {
            var data = Data()
            for action in ledger.actions {
                data.append(try encoder.encode(action))
                data.append(0x0A)
            }
            projections.append(try prepareLedgerProjection(
                data,
                id: "action-ledger",
                path: ".xcircuite/runs/\(ledger.runID)/actions.jsonl",
                format: .text
            ))
        }
        return projections
    }

    private func verifyDecisionProjections(for ledger: FlowRunLedger) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let projections = try prepareDecisionProjections(for: ledger, encoder: encoder)
        for projection in projections {
            let path = projection.operation.projectRelativePath
            let url = try rawProjectArtifactURL(
                for: projection.binding.requireLocalRelativePath()
            )
            guard fileManager.fileExists(atPath: url.path(percentEncoded: false)) else {
                throw FlowRunLedgerPersistenceError.artifactIntegrityFailure(
                    path: path,
                    reason: "missing"
                )
            }
            let actual = try Data(contentsOf: url, options: [.mappedIfSafe])
            guard actual == projection.operation.content else {
                throw FlowRunLedgerPersistenceError.artifactIntegrityFailure(
                    path: path,
                    reason: "decision-projection-mismatch"
                )
            }
        }
    }

    private func artifactReferenceOrder(
        _ lhs: ArtifactReference,
        _ rhs: ArtifactReference
    ) -> Bool {
        if lhs.id.description != rhs.id.description {
            return lhs.id.description < rhs.id.description
        }
        if lhs.descriptor.role.rawValue != rhs.descriptor.role.rawValue {
            return lhs.descriptor.role.rawValue < rhs.descriptor.role.rawValue
        }
        if lhs.descriptor.kind.rawValue != rhs.descriptor.kind.rawValue {
            return lhs.descriptor.kind.rawValue < rhs.descriptor.kind.rawValue
        }
        return lhs.descriptor.format.rawValue < rhs.descriptor.format.rawValue
    }

    private func artifactBindingOrder(
        _ lhs: FlowArtifactBinding,
        _ rhs: FlowArtifactBinding
    ) -> Bool {
        (lhs.path, lhs.logicalID, lhs.reference.id.description)
            < (rhs.path, rhs.logicalID, rhs.reference.id.description)
    }

    private func prepareLedgerProjection(
        _ data: Data,
        id: String,
        path: String,
        format: ArtifactFormat
    ) throws -> (binding: FlowArtifactBinding, operation: XcircuiteWorkspaceTransaction.Operation) {
        let relativePath = try artifactRelativePath(path)
        let binding = try makeBinding(
            content: data,
            logicalID: id,
            relativePath: relativePath,
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: format
            ),
            producer: nil
        )
        _ = try rawProjectArtifactURL(for: relativePath)
        return (
            binding,
            XcircuiteWorkspaceTransaction.Operation(
                projectRelativePath: path,
                content: data
            )
        )
    }

    public func persistArtifact(
        content: Data,
        logicalID: String,
        relativePath: ArtifactRelativePath,
        descriptor: ArtifactDescriptor,
        runID: String,
        producer: ProducerIdentity?,
        mode: FlowArtifactPersistenceMode
    ) async throws -> FlowArtifactBinding {
        if let binding = try await persistTerminalPlanningArtifactIfRequired(
            content: content,
            logicalID: logicalID,
            relativePath: relativePath,
            descriptor: descriptor,
            runID: runID,
            producer: producer,
            mode: mode
        ) {
            return binding
        }
        return try persistRunArtifact(
            content: content,
            logicalID: logicalID,
            relativePath: relativePath,
            descriptor: descriptor,
            runID: runID,
            producer: producer,
            mode: mode,
            permitsRunControlPath: false
        ) { _ in }
    }

    private func persistTerminalPlanningArtifactIfRequired(
        content: Data,
        logicalID: String,
        relativePath: ArtifactRelativePath,
        descriptor: ArtifactDescriptor,
        runID: String,
        producer: ProducerIdentity?,
        mode: FlowArtifactPersistenceMode
    ) async throws -> FlowArtifactBinding? {
        let ledger = try loadRunLedgerMetadata(runID: runID)
        guard ledger.runManifest.status.isTerminal else {
            return nil
        }
        let originalPath = relativePath.stringValue
        _ = try rawProjectArtifactURL(for: relativePath)
        let runPrefix = ".xcircuite/runs/\(runID)/"
        guard originalPath.hasPrefix(runPrefix),
              descriptor.role == .output else {
            return nil
        }
        let relativePath = String(originalPath.dropFirst(runPrefix.count))
        let isPlanningOutput = relativePath.hasPrefix("planning/")
            || relativePath.hasPrefix("design-diffs/")
        guard isPlanningOutput,
              mode == .immutable || mode == .replaceable else {
            return nil
        }

        let digest = try SHA256ContentDigester().digest(data: content, using: .sha256)
        let digestToken = String(digest.hexadecimalValue.prefix(16))
        let originalNSString = originalPath as NSString
        let pathExtension = originalNSString.pathExtension
        let fileName = (originalNSString.deletingPathExtension as NSString)
            .lastPathComponent
        let isContentAddressed = fileName.contains(digest.hexadecimalValue)
        let snapshotPath: String
        if isContentAddressed {
            snapshotPath = originalPath
        } else {
            let snapshotName = pathExtension.isEmpty
                ? "\(fileName)-\(digestToken)"
                : "\(fileName)-\(digestToken).\(pathExtension)"
            snapshotPath = (originalNSString.deletingLastPathComponent as NSString)
                .appendingPathComponent(snapshotName)
        }
        let binding = try makeBinding(
            content: content,
            logicalID: logicalID,
            relativePath: artifactRelativePath(snapshotPath),
            descriptor: descriptor,
            producer: producer
        )
        let action = FlowRunActionRecord(
            actionID: "planning.capture-artifact-\(logicalID)-\(digestToken)",
            runID: runID,
            actor: FlowRunActor(kind: .system, identifier: "xcircuite-workspace"),
            actionKind: "planning.captureArtifact",
            status: .succeeded,
            outputs: [binding.reference],
            createdAt: ledger.runManifest.finishedAt ?? ledger.runManifest.updatedAt
        )
        _ = try await appendActionArtifacts(
            [XcircuitePreparedArtifact(binding: binding, content: content)],
            action: action
        )
        return binding
    }

    public func persistRunControlArtifact(
        content: Data,
        logicalID: String,
        relativePath: ArtifactRelativePath,
        descriptor: ArtifactDescriptor,
        runID: String,
        mode: FlowArtifactPersistenceMode
    ) async throws -> FlowArtifactBinding {
        let projectRelativePath = try projectRelativeRunControlPath(relativePath)
        return try persistRunArtifact(
            content: content,
            logicalID: logicalID,
            relativePath: projectRelativePath,
            descriptor: descriptor,
            runID: runID,
            producer: nil,
            mode: mode,
            permitsRunControlPath: true
        ) { _ in }
    }

    func persistRunArtifact(
        content: Data,
        logicalID: String,
        relativePath: ArtifactRelativePath,
        descriptor: ArtifactDescriptor,
        runID: String,
        producer: ProducerIdentity?,
        mode: FlowArtifactPersistenceMode,
        permitsRunControlPath: Bool,
        updatingLedger updateLedger: (inout FlowRunLedger) throws -> Void
    ) throws -> FlowArtifactBinding {
        try FlowIdentifierValidator().validate(runID, kind: .runID)
        let projectRelativePath = relativePath.stringValue
        _ = try rawProjectArtifactURL(for: relativePath)
        try validateRunArtifactPath(
            projectRelativePath,
            runID: runID,
            permitsRunControlPath: permitsRunControlPath
        )
        let binding = try makeBinding(
            content: content,
            logicalID: logicalID,
            relativePath: relativePath,
            descriptor: descriptor,
            producer: producer
        )
        try persistRunArtifactTransaction(
            content: content,
            binding: binding,
            runID: runID,
            projectRelativePath: projectRelativePath,
            mode: mode,
            updatingLedger: updateLedger
        )
        return binding
    }

    public func loadArtifactContent(
        for binding: FlowArtifactBinding
    ) async throws -> Data {
        do {
            return try await XcircuiteWorkspaceArtifactReader(
                projectRoot: projectRoot,
                rootID: artifactRootID
            ).data(for: binding)
        } catch let error as XcircuiteWorkspaceStoreError {
            throw error
        } catch ArtifactAccessError.resourceUnavailable {
            throw XcircuiteWorkspaceStoreError.missingArtifact(binding.path)
        } catch ArtifactAccessError.byteCountMismatch(let expected, let actual) {
            throw XcircuiteWorkspaceStoreError.artifactIntegrityFailed(
                path: binding.availabilityDescription,
                issues: [.byteCountMismatch(expected: expected, actual: actual)]
            )
        } catch ArtifactAccessError.contentDigestMismatch(let expected, let actual) {
            throw XcircuiteWorkspaceStoreError.artifactIntegrityFailed(
                path: binding.availabilityDescription,
                issues: [.digestMismatch(expected: expected, actual: actual)]
            )
        } catch ArtifactAccessError.nonRegularResource {
            throw XcircuiteWorkspaceStoreError.artifactIntegrityFailed(
                path: binding.availabilityDescription,
                issues: [.notRegularFile(binding.availabilityDescription)]
            )
        } catch {
            throw XcircuiteWorkspaceStoreError.readFailed(error.localizedDescription)
        }
    }

    public func loadArtifactContent(
        at relativePath: ArtifactRelativePath
    ) async throws -> Data? {
        let projectRelativePath = try projectRelativeHostedPath(relativePath)
        let path = projectRelativePath.stringValue
        let source = try rawProjectArtifactURL(for: projectRelativePath)
        do {
            guard fileManager.fileExists(atPath: source.path(percentEncoded: false)) else {
                return nil
            }
            return try Data(contentsOf: source, options: [.mappedIfSafe])
        } catch let error as XcircuiteWorkspaceStoreError {
            throw error
        } catch CocoaError.fileNoSuchFile {
            return nil
        } catch {
            throw XcircuiteWorkspaceStoreError.readFailed("\(path): \(error.localizedDescription)")
        }
    }

    public func artifactExists(
        at relativePath: ArtifactRelativePath
    ) async throws -> Bool {
        let source = try rawProjectArtifactURL(
            for: projectRelativeHostedPath(relativePath)
        )
        return fileManager.fileExists(atPath: source.path(percentEncoded: false))
    }

    private func projectRelativeRunControlPath(
        _ relativePath: ArtifactRelativePath
    ) throws -> ArtifactRelativePath {
        let path = relativePath.stringValue
        if path.hasPrefix(".xcircuite/runs/") {
            return relativePath
        }
        guard path.hasPrefix("runs/") else {
            throw XcircuiteWorkspaceStoreError.invalidArtifactLocation(path)
        }
        return try ArtifactRelativePath(segments: [".xcircuite"] + relativePath.segments)
    }

    private func projectRelativeHostedPath(
        _ relativePath: ArtifactRelativePath
    ) throws -> ArtifactRelativePath {
        relativePath.stringValue.hasPrefix("runs/")
            ? try projectRelativeRunControlPath(relativePath)
            : relativePath
    }

    /// Loads a standard project artifact without remapping it into `.xcircuite`.
    public func loadProjectArtifactContent(at relativePath: ArtifactRelativePath) throws -> Data? {
        let source = try rawProjectArtifactURL(for: relativePath)
        guard fileManager.fileExists(atPath: source.path(percentEncoded: false)) else {
            return nil
        }
        do {
            return try Data(contentsOf: source, options: [.mappedIfSafe])
        } catch {
            throw XcircuiteWorkspaceStoreError.readFailed(error.localizedDescription)
        }
    }

    /// Checks a standard project artifact without remapping it into `.xcircuite`.
    public func projectArtifactExists(at relativePath: ArtifactRelativePath) throws -> Bool {
        let source = try rawProjectArtifactURL(for: relativePath)
        return fileManager.fileExists(atPath: source.path(percentEncoded: false))
    }

    public func prepareRun(
        runID: String,
        requireNew: Bool
    ) async throws {
        try FlowIdentifierValidator().validate(runID, kind: .runID)
        try createWorkspace()
        let url = try workspaceURL(relativePath: ".xcircuite/runs/\(runID)")
        if requireNew, fileManager.fileExists(atPath: url.path(percentEncoded: false)) {
            throw FlowExecutionError.duplicateRunID(runID)
        }
        try ensureWorkspaceDirectory(at: ".xcircuite/runs/\(runID)")
    }

    public func runWorkspaceURL(runID: String) async throws -> URL {
        try FlowIdentifierValidator().validate(runID, kind: .runID)
        return try workspaceURL(relativePath: ".xcircuite/runs/\(runID)")
    }

    public func loadApproval(
        runID: String,
        stageID: String
    ) async throws -> FlowApprovalRecord? {
        try loadRunApprovals(runID: runID).last { $0.stageID == stageID }
    }

    public func loadCancellationRequest(
        runID: String
    ) async throws -> FlowRunCancellationRequest? {
        try FlowIdentifierValidator().validate(runID, kind: .runID)
        let path = ".xcircuite/runs/\(runID)/cancellation.json"
        let lockURL = workspaceRoot.appending(path: ".workspace.lock")
        return try XcircuiteWorkspaceFileLock.withExclusiveLock(at: lockURL) {
            try transactionCoordinator.recoverPendingTransactions()
            let ledgerURL = try workspaceURL(relativePath: ledgerRelativePath(for: runID))
            guard fileManager.fileExists(atPath: ledgerURL.path(percentEncoded: false)) else {
                throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: runID)
            }
            let ledger: FlowRunLedger
            do {
                ledger = try JSONDecoder().decode(
                    FlowRunLedger.self,
                    from: Data(contentsOf: ledgerURL, options: [.mappedIfSafe])
                )
            } catch {
                throw FlowRunLedgerPersistenceError.decodingFailed(error.localizedDescription)
            }
            try validateLedgerProjection(ledger, requestedRunID: runID)
            guard let binding = ledger.artifacts.first(where: {
                $0.path == path
            }) else {
                guard ledger.cancellationRequest == nil else {
                    throw FlowRunLedgerPersistenceError.decodingFailed(
                        "Cancellation request exists without a retained projection for \(runID)."
                    )
                }
                return nil
            }
            let integrity = try verifyBindingSynchronously(binding)
            guard integrity.isVerified else {
                throw FlowRunLedgerPersistenceError.artifactIntegrityFailure(
                    path: path,
                    reason: integrity.issues.map { $0.code.rawValue }.joined(separator: ",")
                )
            }
            let request: FlowRunCancellationRequest
            do {
                request = try JSONDecoder().decode(
                    FlowRunCancellationRequest.self,
                    from: readWorkspaceContent(relativePath: path)
                )
            } catch {
                throw XcircuiteWorkspaceStoreError.decodeFailed(error.localizedDescription)
            }
            guard request.runID == runID else {
                throw XcircuiteWorkspaceStoreError.decodeFailed(
                    "Cancellation request run ID does not match \(runID)."
                )
            }
            guard ledger.cancellationRequest == request else {
                throw FlowRunLedgerPersistenceError.decodingFailed(
                    "Cancellation projection and run ledger differ for \(runID)."
                )
            }
            return request
        }
    }

    public func appendProgressEvent(
        runID: String,
        kind: FlowRunProgressEventKind,
        stageID: String?,
        stageStatus: FlowStageStatus?,
        runStatus: FlowRunStatus?,
        message: String,
        createdAt: Date
    ) async throws -> FlowRunProgressEvent {
        try FlowIdentifierValidator().validate(runID, kind: .runID)
        let path = ".xcircuite/runs/\(runID)/progress.jsonl"
        try createWorkspace()
        let ledgerPath = ledgerRelativePath(for: runID)
        let ledgerURL = try workspaceURL(relativePath: ledgerPath)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let lockURL = workspaceRoot.appending(path: ".workspace.lock")
        return try XcircuiteWorkspaceFileLock.withExclusiveLock(at: lockURL) {
            try transactionCoordinator.recoverPendingTransactions()
            guard fileManager.fileExists(atPath: ledgerURL.path(percentEncoded: false)) else {
                throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: runID)
            }
            var ledger: FlowRunLedger
            do {
                ledger = try JSONDecoder().decode(
                    FlowRunLedger.self,
                    from: Data(contentsOf: ledgerURL, options: [.mappedIfSafe])
                )
            } catch {
                throw FlowRunLedgerPersistenceError.decodingFailed(error.localizedDescription)
            }
            try validateLedgerProjection(ledger, requestedRunID: runID)
            guard !ledger.runManifest.status.isTerminal else {
                throw XcircuiteWorkspaceStoreError.terminalRunArtifactMutation(
                    runID: runID,
                    path: path
                )
            }
            if let retainedProgress = ledger.artifacts.first(where: {
                $0.path == path
            }) {
                let integrity = try verifyBindingSynchronously(retainedProgress)
                guard integrity.isVerified else {
                    throw FlowRunLedgerPersistenceError.artifactIntegrityFailure(
                        path: path,
                        reason: integrity.issues.map { $0.code.rawValue }.joined(separator: ",")
                    )
                }
            }
            let sequence = (ledger.progressEvents.map(\.sequence).max() ?? 0) + 1
            let event = FlowRunProgressEvent(
                runID: runID,
                sequence: sequence,
                kind: kind,
                stageID: stageID,
                stageStatus: stageStatus,
                runStatus: runStatus,
                message: message,
                createdAt: createdAt
            )
            var updated: Data
            do {
                updated = try readWorkspaceContent(relativePath: path)
            } catch XcircuiteWorkspaceStoreError.missingArtifact {
                updated = Data()
            }
            let persistedEvents = try updated.split(separator: 0x0A).map {
                try JSONDecoder().decode(FlowRunProgressEvent.self, from: Data($0))
            }
            guard persistedEvents == ledger.progressEvents else {
                throw FlowRunLedgerPersistenceError.decodingFailed(
                    "Progress projection and run ledger differ for \(runID)."
                )
            }
            updated.append(try encoder.encode(event))
            updated.append(0x0A)
            let binding = try makeBinding(
                content: updated,
                logicalID: "run-progress",
                relativePath: artifactRelativePath(path),
                descriptor: ArtifactDescriptor(
                    role: .output,
                    kind: .report,
                    format: .text
                ),
                producer: nil
            )
            ledger.artifacts.removeAll {
                sameMaterialization($0.availability, binding.availability)
            }
            ledger.artifacts.append(binding)
            ledger.artifacts.sort(by: artifactBindingOrder)
            ledger.progressEvents.append(event)
            ledger.progressEvents.sort { $0.sequence < $1.sequence }
            let currentManifest = ledger.runManifest
            ledger.runManifest = try FlowRunManifest(
                runID: currentManifest.runID,
                status: currentManifest.status,
                revision: currentManifest.revision + 1,
                actor: currentManifest.actor,
                intent: currentManifest.intent,
                parentRunID: currentManifest.parentRunID,
                createdAt: currentManifest.createdAt,
                updatedAt: max(Date(), currentManifest.updatedAt),
                startedAt: currentManifest.startedAt,
                finishedAt: currentManifest.finishedAt,
                artifacts: ledger.artifacts
            )
            try transactionCoordinator.commit(
                [
                    XcircuiteWorkspaceTransaction.Operation(
                        projectRelativePath: path,
                        content: updated
                    ),
                    XcircuiteWorkspaceTransaction.Operation(
                        projectRelativePath: runManifestRelativePath(for: runID),
                        content: try encoder.encode(ledger.runManifest)
                    ),
                    XcircuiteWorkspaceTransaction.Operation(
                        projectRelativePath: ledgerPath,
                        content: try encoder.encode(ledger)
                    ),
                ],
                fault: transactionFault
            )
            return event
        }
    }

    public func loadProgressEvents(
        runID: String
    ) async throws -> [FlowRunProgressEvent] {
        try FlowIdentifierValidator().validate(runID, kind: .runID)
        let path = ".xcircuite/runs/\(runID)/progress.jsonl"
        let lockURL = workspaceRoot.appending(path: ".workspace.lock")
        return try XcircuiteWorkspaceFileLock.withExclusiveLock(at: lockURL) {
            try transactionCoordinator.recoverPendingTransactions()
            let ledgerURL = try workspaceURL(relativePath: ledgerRelativePath(for: runID))
            guard fileManager.fileExists(atPath: ledgerURL.path(percentEncoded: false)) else {
                throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: runID)
            }
            let ledger: FlowRunLedger
            do {
                ledger = try JSONDecoder().decode(
                    FlowRunLedger.self,
                    from: Data(contentsOf: ledgerURL, options: [.mappedIfSafe])
                )
            } catch {
                throw FlowRunLedgerPersistenceError.decodingFailed(error.localizedDescription)
            }
            try validateLedgerProjection(ledger, requestedRunID: runID)
            guard let binding = ledger.artifacts.first(where: {
                $0.path == path
            }) else {
                guard ledger.progressEvents.isEmpty else {
                    throw FlowRunLedgerPersistenceError.decodingFailed(
                        "Progress events exist without a retained projection for \(runID)."
                    )
                }
                return []
            }
            let integrity = try verifyBindingSynchronously(binding)
            guard integrity.isVerified else {
                throw FlowRunLedgerPersistenceError.artifactIntegrityFailure(
                    path: path,
                    reason: integrity.issues.map { $0.code.rawValue }.joined(separator: ",")
                )
            }
            let content = try readWorkspaceContent(relativePath: path)
            let events = try content.split(separator: 0x0A).map {
                try JSONDecoder().decode(FlowRunProgressEvent.self, from: Data($0))
            }
            guard events == ledger.progressEvents else {
                throw FlowRunLedgerPersistenceError.decodingFailed(
                    "Progress projection and run ledger differ for \(runID)."
                )
            }
            return events
        }
    }

    public func persistCancellationRequest(
        _ request: FlowRunCancellationRequest,
    ) async throws -> FlowArtifactBinding {
        try FlowIdentifierValidator().validate(request.runID, kind: .runID)
        guard !request.requestedBy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw XcircuiteWorkspaceStoreError.invalidCancellationRequest(
                "requestedBy must not be empty."
            )
        }
        guard !request.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw XcircuiteWorkspaceStoreError.invalidCancellationRequest(
                "reason must not be empty."
            )
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try persistRunArtifact(
            content: encoder.encode(request),
            logicalID: "run-cancellation-request",
            relativePath: artifactRelativePath(
                ".xcircuite/runs/\(request.runID)/cancellation.json"
            ),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            ),
            runID: request.runID,
            producer: nil,
            mode: .replaceable,
            permitsRunControlPath: true
        ) { ledger in
            ledger.cancellationRequest = request
        }
    }

    public func runControlArtifacts(
        runID: String,
    ) async throws -> [FlowArtifactBinding] {
        do {
            let ledger = try await loadRunLedger(runID: runID)
            let paths = Set([
                ".xcircuite/runs/\(runID)/progress.jsonl",
                ".xcircuite/runs/\(runID)/cancellation.json",
            ])
            return ledger.artifacts.filter { paths.contains($0.path) }
        } catch FlowRunLedgerPersistenceError.resumeTargetNotFound {
            return []
        }
    }

    public func loadArtifactEnvelopeRecords(
        runID: String,
    ) async throws -> [FlowArtifactEnvelopeRecord] {
        let ledger = try await loadRunLedger(runID: runID)
        var records: [FlowArtifactEnvelopeRecord] = []
        for binding in ledger.artifacts where binding.path.contains("/evidence/") {
            let content = try await loadArtifactContent(for: binding)
            let envelope = try JSONDecoder().decode(FlowArtifactEnvelope.self, from: content)
            records.append(
                FlowArtifactEnvelopeRecord(
                    envelope: envelope,
                    persistedAt: ledger.runManifest.updatedAt
                )
            )
        }
        return records
    }

    public func persistCrossArtifactEvaluation(
        _ evaluation: FlowCrossArtifactEvaluation
    ) async throws -> FlowArtifactBinding {
        try await RunActionArtifactStore(
            store: self,
            actionKind: "review.persist-cross-artifact-evaluation"
        ).persistCrossArtifactEvaluation(evaluation)
    }

    public func persistLoopIterationSummaries(
        _ iterations: [FlowLoopIterationSummary],
        runID: String
    ) async throws -> FlowArtifactBinding {
        try await RunActionArtifactStore(
            store: self,
            actionKind: "review.persist-loop-iterations"
        ).persistLoopIterationSummaries(iterations, runID: runID)
    }

    public func persistAgentLoopSnapshot(
        _ snapshot: FlowAgentLoopSnapshot
    ) async throws -> FlowArtifactBinding {
        try await RunActionArtifactStore(
            store: self,
            actionKind: "review.persist-loop-snapshot"
        ).persistAgentLoopSnapshot(snapshot)
    }

    public func persistProjectArtifact(
        content: Data,
        logicalID: String,
        relativePath: ArtifactRelativePath,
        descriptor: ArtifactDescriptor,
        producer: ProducerIdentity? = nil,
        mode: FlowArtifactPersistenceMode = .replaceable
    ) async throws -> FlowArtifactBinding {
        let path = relativePath.stringValue
        try XcircuiteWorkspaceLayout.validateProjectRelativePath(path)
        try createWorkspace()
        let destination = try rawProjectArtifactURL(for: relativePath)
        try fileManager.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let binding = try makeBinding(
            content: content,
            logicalID: logicalID,
            relativePath: relativePath,
            descriptor: descriptor,
            producer: producer
        )
        try XcircuiteWorkspaceFileLock.withExclusiveLock(
            at: workspaceRoot.appending(path: ".workspace.lock")
        ) {
            try transactionCoordinator.recoverPendingTransactions()
            let destinationExists = fileManager.fileExists(
                atPath: destination.path(percentEncoded: false)
            )
            switch mode {
            case .createOnly where destinationExists:
                throw XcircuiteWorkspaceStoreError.artifactAlreadyExists(path)
            case .immutable where destinationExists:
                let existing = try Data(contentsOf: destination, options: [.mappedIfSafe])
                guard existing == content else {
                    throw XcircuiteWorkspaceStoreError.immutableArtifactConflict(path)
                }
            case .appendOnly where destinationExists:
                let existing = try Data(contentsOf: destination, options: [.mappedIfSafe])
                guard content.starts(with: existing) else {
                    throw XcircuiteWorkspaceStoreError.appendOnlyArtifactConflict(path)
                }
            case .createOnly, .immutable, .replaceable, .appendOnly:
                break
            }
            var manifest = try loadProjectManifestUnlocked()
            manifest.files.removeAll {
                sameMaterialization($0.availability, binding.availability)
            }
            manifest.files.append(binding)
            manifest.files.sort(by: artifactBindingOrder)
            try manifest.validate()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try transactionCoordinator.commit(
                [
                    XcircuiteWorkspaceTransaction.Operation(
                        projectRelativePath: path,
                        content: content
                    ),
                    XcircuiteWorkspaceTransaction.Operation(
                        projectRelativePath: ".xcircuite/\(XcircuiteWorkspaceLayout.manifestFileName)",
                        content: try encoder.encode(manifest)
                    ),
                ],
                fault: transactionFault
            )
        }
        return binding
    }

    private func ledgerRelativePath(for runID: String) -> String {
        ".xcircuite/runs/\(runID)/ledger.json"
    }

    private func runManifestRelativePath(for runID: String) -> String {
        ".xcircuite/runs/\(runID)/manifest.json"
    }

    private func projectRelativePath(for binding: FlowArtifactBinding) throws -> String {
        let rootID = try binding.requireLocalRootID()
        guard rootID == artifactRootID else {
            throw XcircuiteWorkspaceStoreError.invalidArtifactLocation(
                binding.availabilityDescription
            )
        }
        let path = try binding.requireLocalRelativePath().stringValue
        try XcircuiteWorkspaceLayout.validateProjectRelativePath(path)
        _ = try rawProjectArtifactURL(for: binding.requireLocalRelativePath())
        return path
    }

    private func rawProjectArtifactURL(
        for relativePath: ArtifactRelativePath
    ) throws -> URL {
        let path = relativePath.stringValue
        try XcircuiteWorkspaceLayout.validateProjectRelativePath(path)
        let destination = try XcircuiteWorkspaceLayout(projectRoot: projectRoot)
            .url(forProjectRelativePath: path)
        guard pathBoundary.contains(destination, projectRoot: projectRoot) else {
            throw XcircuiteWorkspaceStoreError.unsafeProjectPath(path)
        }
        return destination
    }

    private func persistRunArtifactTransaction(
        content: Data,
        binding: FlowArtifactBinding,
        runID: String,
        projectRelativePath: String,
        mode: FlowArtifactPersistenceMode,
        updatingLedger updateLedger: (inout FlowRunLedger) throws -> Void
    ) throws {
        try ensureWorkspace()
        let destination = try rawProjectArtifactURL(
            for: binding.requireLocalRelativePath()
        )
        let parent = destination.deletingLastPathComponent()
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        let ledgerPath = ledgerRelativePath(for: runID)
        let ledgerURL = try workspaceURL(relativePath: ledgerPath)
        let lockURL = workspaceRoot.appending(path: ".workspace.lock")

        try XcircuiteWorkspaceFileLock.withExclusiveLock(at: lockURL) {
            try transactionCoordinator.recoverPendingTransactions()
            guard fileManager.fileExists(atPath: ledgerURL.path(percentEncoded: false)) else {
                throw FlowRunLedgerPersistenceError.resumeTargetNotFound(runID: runID)
            }
            let ledgerData = try Data(contentsOf: ledgerURL, options: [.mappedIfSafe])
            var ledger: FlowRunLedger
            do {
                ledger = try JSONDecoder().decode(FlowRunLedger.self, from: ledgerData)
            } catch {
                throw FlowRunLedgerPersistenceError.decodingFailed(error.localizedDescription)
            }
            guard ledger.runID == runID else {
                throw FlowRunLedgerPersistenceError.runIdentifierMismatch(
                    requested: runID,
                    stored: ledger.runID
                )
            }
            try validateLedgerProjection(ledger, requestedRunID: runID)
            let destinationExists = fileManager.fileExists(
                atPath: destination.path(percentEncoded: false)
            )
            if ledger.runManifest.status.isTerminal {
                if destinationExists, mode == .immutable {
                    let existing = try Data(contentsOf: destination, options: [.mappedIfSafe])
                    if existing == content, ledger.artifacts.contains(binding) {
                        return
                    }
                }
                throw XcircuiteWorkspaceStoreError.terminalRunArtifactMutation(
                    runID: runID,
                    path: projectRelativePath
                )
            }
            switch mode {
            case .createOnly where destinationExists:
                throw XcircuiteWorkspaceStoreError.artifactAlreadyExists(projectRelativePath)
            case .immutable where destinationExists:
                let existing = try Data(contentsOf: destination, options: [.mappedIfSafe])
                guard existing == content else {
                    throw XcircuiteWorkspaceStoreError.immutableArtifactConflict(projectRelativePath)
                }
            case .appendOnly where destinationExists:
                let existing = try Data(contentsOf: destination, options: [.mappedIfSafe])
                guard content.starts(with: existing) else {
                    throw XcircuiteWorkspaceStoreError.appendOnlyArtifactConflict(projectRelativePath)
                }
            case .createOnly, .immutable, .replaceable, .appendOnly:
                break
            }

            ledger.artifacts.removeAll {
                sameMaterialization($0.availability, binding.availability)
            }
            ledger.artifacts.append(binding)
            ledger.artifacts.sort(by: artifactBindingOrder)
            try updateLedger(&ledger)
            if ledger.runManifest.status.isTerminal, let evidence = ledger.evidence {
                ledger.evidence = try EvidenceManifest.contentAddressed(
                    provenance: evidence.provenance,
                    artifacts: ledger.artifacts.map(\.reference),
                    digester: SHA256ContentDigester()
                )
            }
            let currentManifest = ledger.runManifest
            ledger.runManifest = try FlowRunManifest(
                runID: currentManifest.runID,
                status: currentManifest.status,
                revision: currentManifest.revision + 1,
                actor: currentManifest.actor,
                intent: currentManifest.intent,
                parentRunID: currentManifest.parentRunID,
                createdAt: currentManifest.createdAt,
                updatedAt: max(Date(), currentManifest.updatedAt),
                startedAt: currentManifest.startedAt,
                finishedAt: currentManifest.finishedAt,
                artifacts: ledger.artifacts
            )

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try transactionCoordinator.commit(
                [
                    XcircuiteWorkspaceTransaction.Operation(
                        projectRelativePath: projectRelativePath,
                        content: content
                    ),
                    XcircuiteWorkspaceTransaction.Operation(
                        projectRelativePath: runManifestRelativePath(for: runID),
                        content: try encoder.encode(ledger.runManifest)
                    ),
                    XcircuiteWorkspaceTransaction.Operation(
                        projectRelativePath: ledgerPath,
                        content: try encoder.encode(ledger)
                    ),
                ],
                fault: transactionFault
            )
        }
    }

    private func refreshTerminalEvidenceProjection(
        in ledger: inout FlowRunLedger
    ) throws {
        guard ledger.runManifest.status.isTerminal else {
            return
        }
        guard let evidence = ledger.evidence else {
            throw FlowRunLedgerPersistenceError.invalidTerminalProjection(
                runID: ledger.runID,
                issue: .unexpectedDecisionProjectionMutation
            )
        }
        ledger.evidence = try EvidenceManifest.contentAddressed(
            schemaVersion: evidence.schemaVersion,
            provenance: evidence.provenance,
            artifacts: ledger.artifacts.map(\.reference),
            digester: SHA256ContentDigester()
        )
    }

    private func validateRetainedArtifactLineage(
        current: FlowRunLedger,
        proposed: FlowRunLedger
    ) throws {
        let appendOnlyProjections: [(String, Bool)] = [
            ("actions", proposed.actions.starts(with: current.actions)),
            (
                "suggestedActionSelections",
                proposed.suggestedActionSelections.starts(with: current.suggestedActionSelections)
            ),
            ("approvals", proposed.approvals.starts(with: current.approvals)),
        ]
        if let changed = appendOnlyProjections.first(where: { !$0.1 }) {
            throw FlowRunLedgerPersistenceError.protectedProjectionMutation(
                runID: current.runID,
                field: changed.0
            )
        }

        for retained in current.artifacts {
            guard proposed.artifacts.contains(retained) else {
                throw FlowRunLedgerPersistenceError.artifactReferenceMutation(
                    runID: current.runID,
                    path: retained.path
                )
            }
        }

        for proposedReference in proposed.artifacts {
            let retainedAliases = current.artifacts.filter {
                sameMaterialization($0.availability, proposedReference.availability)
            }
            if retainedAliases.contains(where: {
                $0.reference.id != proposedReference.reference.id
                    || $0.producer != proposedReference.producer
                    || ($0.logicalID == proposedReference.logicalID && $0 != proposedReference)
            }) {
                throw FlowRunLedgerPersistenceError.artifactReferenceMutation(
                    runID: current.runID,
                    path: proposedReference.path
                )
            }
        }
    }

    private func loadProjectManifestUnlocked() throws -> XcircuiteProjectManifest {
        let manifestURL = XcircuiteWorkspaceLayout(projectRoot: projectRoot).manifestURL
        do {
            return try JSONDecoder().decode(
                XcircuiteProjectManifest.self,
                from: Data(contentsOf: manifestURL, options: [.mappedIfSafe])
            )
        } catch let error as XcircuiteWorkspaceStoreError {
            throw error
        } catch {
            throw XcircuiteWorkspaceStoreError.decodeFailed(error.localizedDescription)
        }
    }

    private func makeBinding(
        content: Data,
        logicalID: String,
        relativePath: ArtifactRelativePath,
        descriptor: ArtifactDescriptor,
        producer: ProducerIdentity?
    ) throws -> FlowArtifactBinding {
        _ = try rawProjectArtifactURL(for: relativePath)
        let digest = try SHA256ContentDigester().digest(data: content)
        let reference = try ArtifactReference(
            digest: digest,
            byteCount: UInt64(content.count),
            descriptor: descriptor
        )
        return try FlowArtifactBinding(
            logicalID: logicalID,
            reference: reference,
            availability: .local(
                artifactID: reference.id,
                rootID: artifactRootID,
                relativePath: relativePath
            ),
            producer: producer
        )
    }

    private func artifactRelativePath(_ path: String) throws -> ArtifactRelativePath {
        try XcircuiteWorkspaceLayout.validateProjectRelativePath(path)
        return try ArtifactRelativePath(
            segments: path.split(separator: "/").map(String.init)
        )
    }

    private func sameMaterialization(
        _ lhs: ArtifactAvailability,
        _ rhs: ArtifactAvailability
    ) -> Bool {
        switch (lhs, rhs) {
        case let (.local(_, leftRoot, leftPath), .local(_, rightRoot, rightPath)):
            leftRoot == rightRoot && leftPath == rightPath
        case let (.service(_, leftResource), .service(_, rightResource)):
            leftResource == rightResource
        default:
            false
        }
    }

    private func verifyBindingSynchronously(
        _ binding: FlowArtifactBinding
    ) throws -> ArtifactIntegrity {
        let rootID = try binding.requireLocalRootID()
        guard rootID == artifactRootID else {
            throw XcircuiteWorkspaceStoreError.invalidArtifactLocation(
                binding.availabilityDescription
            )
        }
        let source = try rawProjectArtifactURL(
            for: binding.requireLocalRelativePath()
        )
        guard fileManager.fileExists(atPath: source.path(percentEncoded: false)) else {
            return ArtifactIntegrity(issues: [.missingFile(source.path)])
        }
        let data = try Data(contentsOf: source, options: [.mappedIfSafe])
        var issues: [ArtifactIntegrityIssue] = []
        if UInt64(data.count) != binding.reference.byteCount {
            issues.append(
                .byteCountMismatch(
                    expected: binding.reference.byteCount,
                    actual: UInt64(data.count)
                )
            )
        }
        let digest = try SHA256ContentDigester().digest(data: data)
        if digest != binding.reference.digest {
            issues.append(
                .digestMismatch(
                    expected: binding.reference.digest,
                    actual: digest
                )
            )
        }
        return ArtifactIntegrity(issues: issues)
    }

    private func requireUniqueBinding(
        for reference: ArtifactReference
    ) throws -> FlowArtifactBinding {
        let projectManifest = try loadProjectManifestUnlocked()
        var candidates = projectManifest.files.filter { $0.reference == reference }
        for run in projectManifest.runs {
            let manifestURL = try rawProjectArtifactURL(
                for: artifactRelativePath(run.manifestPath)
            )
            guard fileManager.fileExists(atPath: manifestURL.path(percentEncoded: false)) else {
                continue
            }
            let manifest = try JSONDecoder().decode(
                FlowRunManifest.self,
                from: Data(contentsOf: manifestURL, options: [.mappedIfSafe])
            )
            candidates.append(contentsOf: manifest.artifacts.filter {
                $0.reference == reference
            })
        }
        let unique = FlowArtifactBinding.distinctAvailabilityBindings(for: reference, in: candidates)
        guard unique.count == 1, let binding = unique.first else {
            throw XcircuiteWorkspaceStoreError.readFailed(
                "expected one availability binding for \(reference.id.description), found \(unique.count)"
            )
        }
        return binding
    }

    private func flowBinding(
        from binding: ReleaseArtifactBinding
    ) throws -> FlowArtifactBinding {
        try FlowArtifactBinding(
            logicalID: binding.logicalID,
            reference: binding.reference,
            availability: binding.availability
        )
    }

    private func validateRunArtifactPath(
        _ path: String,
        runID: String,
        permitsRunControlPath: Bool
    ) throws {
        let runPrefix = ".xcircuite/runs/\(runID)/"
        let runsPrefix = ".xcircuite/runs/"
        if path.hasPrefix(runsPrefix), !path.hasPrefix(runPrefix) {
            throw XcircuiteWorkspaceStoreError.artifactOutsideRun(
                path: path,
                runID: runID
            )
        }
        guard path.hasPrefix(runPrefix) else {
            return
        }
        guard !permitsRunControlPath else {
            return
        }
        let relativePath = String(path.dropFirst(runPrefix.count))
        let rootControlPaths: Set<String> = [
            "actions.jsonl",
            "cancellation.json",
            "ledger.json",
            "manifest.json",
            "plan.json",
            "progress.jsonl",
            "toolchain.json",
        ]
        let components = relativePath.split(separator: "/", omittingEmptySubsequences: false)
        let isStageControlPath = components.count == 3
            && components[0] == "stages"
            && (components[2] == "result.json" || components[2] == "attempts.json")
        guard !rootControlPaths.contains(relativePath),
              !relativePath.hasPrefix("approvals/"),
              !isStageControlPath else {
            throw XcircuiteWorkspaceStoreError.reservedRunControlPath(path)
        }
    }

    private func workspaceURL(relativePath: String) throws -> URL {
        let workspaceRelativePath = try workspaceRelativePath(fromProjectRelativePath: relativePath)
        let destination = workspaceRoot.appending(path: workspaceRelativePath).standardizedFileURL
        guard pathBoundary.contains(destination, projectRoot: workspaceRoot) else {
            throw XcircuiteWorkspaceStoreError.pathOutsideWorkspace(relativePath)
        }
        return destination
    }

    private func readWorkspaceContent(relativePath: String) throws -> Data {
        let source = try workspaceURL(relativePath: relativePath)
        guard fileManager.fileExists(atPath: source.path(percentEncoded: false)) else {
            throw XcircuiteWorkspaceStoreError.missingArtifact(relativePath)
        }
        return try Data(contentsOf: source, options: [.mappedIfSafe])
    }
}
