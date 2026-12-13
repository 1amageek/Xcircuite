import Foundation
import CircuiteFoundation
import CircuiteFoundationFileSystem
import DesignFlowKernel

extension XcircuiteCandidatePlanGenerator {
    func projectURL(for relativePath: String, projectRoot: URL) throws -> URL {
        guard !relativePath.isEmpty, !relativePath.hasPrefix("/") else {
            throw XcircuiteCandidatePlanGenerationError.invalidArtifactReference(
                path: relativePath,
                reason: "project artifact path must be relative"
            )
        }
        let url = projectRoot.appending(path: relativePath).standardizedFileURL
        guard ProjectPathBoundary().contains(url, projectRoot: projectRoot) else {
            throw XcircuiteRuntimeError.artifactOutsideProject(
                path: url.path(percentEncoded: false),
                projectRoot: projectRoot.path(percentEncoded: false)
            )
        }
        return url
    }

    func loadRunManifest(runID: String) async throws -> FlowRunManifest {
        try await workspaceStore.loadRunManifest(runID: runID)
    }

    func loadRequiredActionDomainSnapshot(
        manifest: FlowRunManifest,
        runID: String,
        projectRoot: URL
    ) async throws -> ActionDomainSnapshotContext {
        let resolved = try await XcircuiteActionDomainSnapshotResolver(
            workspaceStore: workspaceStore
        ).loadRequiredDefault(
            manifest: manifest,
            runID: runID,
            projectRoot: projectRoot
        )
        return ActionDomainSnapshotContext(snapshot: resolved.snapshot, reference: resolved.reference)
    }

    func loadRejectedPlanFeedback(
        request: XcircuiteCandidatePlanGenerationRequest,
        manifest: FlowRunManifest,
        projectRoot: URL
    ) async throws -> XcircuiteRejectedPlanFeedbackSummary {
        let selector = request.rejectedPlansArtifactID
        let explicitPath = request.rejectedPlansPath
        let path: String
        let text: String
        var match: FlowArtifactBinding?
        for binding in manifest.artifacts {
            if let explicitPath, binding.path != explicitPath { continue }
            if let selector {
                guard binding.logicalID == selector || binding.reference.id.description == selector else {
                    continue
                }
            } else if explicitPath == nil, binding.logicalID != XcircuitePlanningArtifactStore.rejectedPlansArtifactID {
                continue
            }
            guard match == nil else {
                throw XcircuiteCandidatePlanGenerationError.invalidArtifactReference(
                    path: binding.path,
                    reason: "Ambiguous rejection history. Select an exact content ID or path."
                )
            }
            match = binding
        }
        if let binding = match {
            path = binding.path
            guard binding.format == .text else {
                throw XcircuiteCandidatePlanGenerationError.invalidArtifactReference(
                    path: path, reason: "Rejection history must be a text artifact."
                )
            }
            let bytes: Data
            do {
                bytes = try await workspaceStore.loadArtifactContent(for: binding)
            } catch XcircuiteWorkspaceStoreError.artifactIntegrityFailed(_, let issues) {
                let integrity = ArtifactIntegrity(issues: issues)
                throw XcircuiteCandidatePlanGenerationError.artifactIntegrityFailed(
                    path: path, status: integrity.flowVerificationStatus,
                    message: integrity.diagnosticMessage
                )
            }
            guard let verified = String(data: bytes, encoding: .utf8) else {
                throw XcircuiteCandidatePlanGenerationError.invalidArtifactReference(
                    path: path, reason: "Rejection history must be UTF-8."
                )
            }
            text = verified
        } else if let selector {
            throw XcircuiteCandidatePlanGenerationError.artifactNotFound(
                runID: request.runID, artifactID: selector
            )
        } else if let explicitPath {
            let url = try projectURL(for: explicitPath, projectRoot: projectRoot)
            path = explicitPath
            text = try String(contentsOf: url, encoding: .utf8)
        } else {
            return emptyRejectedPlanFeedback(runID: request.runID)
        }
        let records = try readRejectedPlanRecords(text: text, path: path)
        if let mismatched = records.first(where: { $0.runID != request.runID }) {
            throw XcircuiteCandidatePlanGenerationError.runMismatch(
                expected: request.runID,
                actual: mismatched.runID
            )
        }
        return XcircuiteRejectedPlanFeedbackBuilder().makeFeedbackSummary(
            runID: request.runID,
            path: path,
            records: records
        )
    }

    func loadCalibrationContext(
        request: XcircuiteCandidatePlanGenerationRequest,
        manifest: FlowRunManifest,
        projectRoot: URL
    ) throws -> SymbolicCalibrationContext? {
        let useDefaultArtifacts = calibrationLearningEnabled(request.strategy)
        let thresholdProfilePath = try optionalPath(
            explicitPath: request.metricThresholdProfilePath,
            artifactID: request.metricThresholdProfileArtifactID
                ?? (useDefaultArtifacts ? XcircuitePlanningArtifactStore.metricThresholdProfileArtifactID : nil),
            manifest: manifest,
            runID: request.runID,
            projectRoot: projectRoot
        )
        let costCalibrationPath = try optionalPath(
            explicitPath: request.costCalibrationPath,
            artifactID: request.costCalibrationArtifactID
                ?? (useDefaultArtifacts ? XcircuitePlanningArtifactStore.costCalibrationArtifactID : nil),
            manifest: manifest,
            runID: request.runID,
            projectRoot: projectRoot
        )
        let paretoCandidatesPath = try optionalPath(
            explicitPath: request.paretoCandidatesPath,
            artifactID: request.paretoCandidatesArtifactID
                ?? (useDefaultArtifacts ? XcircuitePlanningArtifactStore.paretoCandidatesArtifactID : nil),
            manifest: manifest,
            runID: request.runID,
            projectRoot: projectRoot
        )
        guard thresholdProfilePath != nil || costCalibrationPath != nil || paretoCandidatesPath != nil else {
            return nil
        }
        let thresholdProfile = try thresholdProfilePath.map {
            try readThresholdProfile(path: $0, runID: request.runID, projectRoot: projectRoot)
        }
        let costCalibration = try costCalibrationPath.map {
            try readCostCalibration(path: $0, runID: request.runID, projectRoot: projectRoot)
        }
        let paretoCandidates = try paretoCandidatesPath.map {
            try readParetoCandidates(path: $0, runID: request.runID, projectRoot: projectRoot)
        } ?? []
        return SymbolicCalibrationContext(
            thresholdProfilePath: thresholdProfilePath,
            thresholdProfile: thresholdProfile,
            costCalibrationPath: costCalibrationPath,
            costCalibration: costCalibration,
            paretoCandidatesPath: paretoCandidatesPath,
            paretoCandidates: paretoCandidates
        )
    }

    func selectPolicy(
        request: XcircuiteCandidatePlanGenerationRequest,
        manifest: FlowRunManifest,
        projectRoot: URL
    ) throws -> SymbolicPolicySelection {
        let calibrationPolicy = try normalizedCalibrationPolicy(request.calibrationPolicy)
        let baseStrategy = request.strategy
        guard calibrationPolicy == "cp7-feedback" else {
            return SymbolicPolicySelection(
                strategy: baseStrategy,
                trace: XcircuiteSymbolicPlannerPolicyTrace(
                    calibrationPolicy: calibrationPolicy,
                    baseStrategy: baseStrategy,
                    selectedStrategy: baseStrategy,
                    usesCalibrationArtifacts: false,
                    reasonCodes: ["calibration-policy-disabled"]
                ),
                metricThresholdProfileBinding: nil,
                costCalibrationBinding: nil,
                paretoCandidatesBinding: nil
            )
        }

        let thresholdProfile = try calibrationArtifactReference(
            explicitPath: request.metricThresholdProfilePath,
            artifactID: request.metricThresholdProfileArtifactID,
            defaultArtifactID: XcircuitePlanningArtifactStore.metricThresholdProfileArtifactID,
            format: .json,
            manifest: manifest,
            runID: request.runID,
            projectRoot: projectRoot
        )
        let costCalibration = try calibrationArtifactReference(
            explicitPath: request.costCalibrationPath,
            artifactID: request.costCalibrationArtifactID,
            defaultArtifactID: XcircuitePlanningArtifactStore.costCalibrationArtifactID,
            format: .json,
            manifest: manifest,
            runID: request.runID,
            projectRoot: projectRoot
        )
        let paretoCandidates = try calibrationArtifactReference(
            explicitPath: request.paretoCandidatesPath,
            artifactID: request.paretoCandidatesArtifactID,
            defaultArtifactID: XcircuitePlanningArtifactStore.paretoCandidatesArtifactID,
            format: .text,
            manifest: manifest,
            runID: request.runID,
            projectRoot: projectRoot
        )
        let availableArtifactCount = [
            thresholdProfile,
            costCalibration,
            paretoCandidates,
        ].compactMap { $0 }.count
        guard availableArtifactCount > 0 else {
            return SymbolicPolicySelection(
                strategy: baseStrategy,
                trace: XcircuiteSymbolicPlannerPolicyTrace(
                    calibrationPolicy: calibrationPolicy,
                    baseStrategy: baseStrategy,
                    selectedStrategy: baseStrategy,
                    usesCalibrationArtifacts: false,
                    reasonCodes: ["cp7-artifacts-not-available"],
                    diagnostics: [
                        "No CP7 calibration artifacts were found in explicit request refs or the run manifest.",
                    ]
                ),
                metricThresholdProfileBinding: nil,
                costCalibrationBinding: nil,
                paretoCandidatesBinding: nil
            )
        }

        let selectedStrategy = calibratedStrategy(for: baseStrategy)
        guard selectedStrategy != baseStrategy || calibrationLearningEnabled(baseStrategy) else {
            return SymbolicPolicySelection(
                strategy: baseStrategy,
                trace: XcircuiteSymbolicPlannerPolicyTrace(
                    calibrationPolicy: calibrationPolicy,
                    baseStrategy: baseStrategy,
                    selectedStrategy: baseStrategy,
                    usesCalibrationArtifacts: false,
                    metricThresholdProfileArtifact: thresholdProfile?.reference,
                    costCalibrationArtifact: costCalibration?.reference,
                    paretoCandidatesArtifact: paretoCandidates?.reference,
                    reasonCodes: ["unsupported-base-strategy-for-cp7-calibration"],
                    diagnostics: [
                        "Base symbolic strategy \(baseStrategy) does not declare CP7 calibration support.",
                    ]
                ),
                metricThresholdProfileBinding: thresholdProfile,
                costCalibrationBinding: costCalibration,
                paretoCandidatesBinding: paretoCandidates
            )
        }

        return SymbolicPolicySelection(
            strategy: selectedStrategy,
            trace: XcircuiteSymbolicPlannerPolicyTrace(
                calibrationPolicy: calibrationPolicy,
                baseStrategy: baseStrategy,
                selectedStrategy: selectedStrategy,
                usesCalibrationArtifacts: true,
                metricThresholdProfileArtifact: thresholdProfile?.reference,
                costCalibrationArtifact: costCalibration?.reference,
                paretoCandidatesArtifact: paretoCandidates?.reference,
                reasonCodes: [
                    "cp7-artifacts-available",
                    "calibrated-symbolic-strategy-selected",
                ]
            ),
            metricThresholdProfileBinding: thresholdProfile,
            costCalibrationBinding: costCalibration,
            paretoCandidatesBinding: paretoCandidates
        )
    }

    func normalizedCalibrationPolicy(_ value: String?) throws -> String {
        let policy = storedCalibrationPolicy(value)
        switch policy {
        case "disabled":
            return "disabled"
        case "cp7-feedback":
            return "cp7-feedback"
        default:
            throw XcircuiteCandidatePlanGenerationError.invalidCalibrationPolicy(policy)
        }
    }

    func storedCalibrationPolicy(_ value: String?) -> String {
        let policy = (value ?? "disabled").trimmingCharacters(in: .whitespacesAndNewlines)
        return policy.isEmpty ? "disabled" : policy
    }

    func calibratedStrategy(for strategy: String) -> String {
        switch strategy {
        case "first-ready-action-per-objective":
            return "calibrated-first-ready-action-per-objective"
        case "state-aware-objective-ordering":
            return "calibrated-state-aware-objective-ordering"
        default:
            return strategy
        }
    }

    func calibrationArtifactReference(
        explicitPath: String?,
        artifactID: String?,
        defaultArtifactID: String,
        format: ArtifactFormat,
        manifest: FlowRunManifest,
        runID: String,
        projectRoot: URL
    ) throws -> FlowArtifactBinding? {
        if let explicitPath {
            return try StageArtifactReferenceBuilder().reference(
                for: projectURL(for: explicitPath, projectRoot: projectRoot),
                projectRoot: projectRoot,
                artifactID: artifactID ?? defaultArtifactID,
                kind: .other,
                format: format
            )
        }
        let resolvedArtifactID = artifactID ?? defaultArtifactID
        return try verifiedManifestArtifactReference(
            artifactID: resolvedArtifactID,
            expectedKind: .other,
            expectedFormat: format,
            manifest: manifest,
            runID: runID,
            projectRoot: projectRoot
        )
    }

    func calibrationLearningEnabled(_ strategy: String) -> Bool {
        strategy == "calibrated-first-ready-action-per-objective"
            || strategy == "calibrated-state-aware-objective-ordering"
    }

    func emptyRejectedPlanFeedback(runID: String) -> XcircuiteRejectedPlanFeedbackSummary {
        XcircuiteRejectedPlanFeedbackSummary(
            runID: runID,
            rejectedPlansPath: nil,
            recordCount: 0,
            candidateFeedback: [],
            globalFeedback: [],
            excludedCandidateIDs: []
        )
    }

    func optionalPath(
        explicitPath: String?,
        artifactID: String?,
        manifest: FlowRunManifest,
        runID: String,
        projectRoot: URL
    ) throws -> String? {
        if let explicitPath {
            _ = try projectURL(for: explicitPath, projectRoot: projectRoot)
            return explicitPath
        }
        guard let artifactID else {
            return nil
        }
        return try verifiedManifestArtifactReference(
            artifactID: artifactID,
            expectedKind: nil,
            expectedFormat: nil,
            manifest: manifest,
            runID: runID,
            projectRoot: projectRoot
        )?.path
    }

    private func readRejectedPlanRecords(
        text: String,
        path: String
    ) throws -> [XcircuiteRejectedPlanRecord] {
        var records: [XcircuiteRejectedPlanRecord] = []
        for (index, line) in text.split(separator: "\n").enumerated() {
            do {
                let data = Data(String(line).utf8)
                records.append(try JSONDecoder().decode(XcircuiteRejectedPlanRecord.self, from: data))
            } catch {
                throw XcircuiteCandidatePlanGenerationError.invalidRejectedPlanJSONLine(
                    path: path,
                    line: index + 1
                )
            }
        }
        return records
    }

    func readThresholdProfile(
        path: String,
        runID: String,
        projectRoot: URL
    ) throws -> XcircuiteMetricThresholdProfile {
        let profile = try JSONDecoder().decode(
            XcircuiteMetricThresholdProfile.self,
            from: Data(contentsOf: projectURL(for: path, projectRoot: projectRoot))
        )
        guard profile.runID == runID else {
            throw XcircuiteCandidatePlanGenerationError.runMismatch(
                expected: runID,
                actual: profile.runID
            )
        }
        return profile
    }

    func readCostCalibration(
        path: String,
        runID: String,
        projectRoot: URL
    ) throws -> XcircuiteCostCalibrationReport {
        let report = try JSONDecoder().decode(
            XcircuiteCostCalibrationReport.self,
            from: Data(contentsOf: projectURL(for: path, projectRoot: projectRoot))
        )
        guard report.runID == runID else {
            throw XcircuiteCandidatePlanGenerationError.runMismatch(
                expected: runID,
                actual: report.runID
            )
        }
        return report
    }

    func readParetoCandidates(
        path: String,
        runID: String,
        projectRoot: URL
    ) throws -> [XcircuiteParetoCandidateSet.Candidate] {
        let url = try projectURL(for: path, projectRoot: projectRoot)
        let text = try String(contentsOf: url, encoding: .utf8)
        var candidates: [XcircuiteParetoCandidateSet.Candidate] = []
        for (index, line) in text.split(separator: "\n").enumerated() {
            do {
                let data = Data(String(line).utf8)
                let candidate = try JSONDecoder().decode(
                    XcircuiteParetoCandidateSet.Candidate.self,
                    from: data
                )
                guard candidate.runID == runID else {
                    throw XcircuiteCandidatePlanGenerationError.runMismatch(
                        expected: runID,
                        actual: candidate.runID
                    )
                }
                candidates.append(candidate)
            } catch let error as XcircuiteCandidatePlanGenerationError {
                throw error
            } catch {
                throw XcircuiteCandidatePlanGenerationError.invalidParetoCandidateJSONLine(
                    path: path,
                    line: index + 1
                )
            }
        }
        return candidates
    }

    func requiredPath(
        explicitPath: String?,
        artifactID: String?,
        manifest: FlowRunManifest,
        runID: String,
        projectRoot: URL
    ) throws -> String {
        if let explicitPath {
            _ = try projectURL(for: explicitPath, projectRoot: projectRoot)
            return explicitPath
        }
        guard let artifactID else {
            throw XcircuiteCandidatePlanGenerationError.missingProblemReference
        }
        guard let reference = try verifiedManifestArtifactReference(
            artifactID: artifactID,
            expectedKind: nil,
            expectedFormat: nil,
            manifest: manifest,
            runID: runID,
            projectRoot: projectRoot
        ) else {
            throw XcircuiteCandidatePlanGenerationError.artifactNotFound(runID: runID, artifactID: artifactID)
        }
        return reference.path
    }

    func verifiedManifestArtifactReference(
        artifactID: String,
        expectedKind: ArtifactKind?,
        expectedFormat: ArtifactFormat?,
        manifest: FlowRunManifest,
        runID: String,
        projectRoot: URL
    ) throws -> FlowArtifactBinding? {
        guard let reference = manifest.artifacts.first(where: { $0.artifactID == artifactID }) else {
            return nil
        }
        if let expectedKind, reference.kind != expectedKind {
            throw XcircuiteCandidatePlanGenerationError.invalidArtifactReference(
                path: reference.path,
                reason: "artifact kind \(reference.kind.rawValue) does not match expected \(expectedKind.rawValue)."
            )
        }
        if let expectedFormat, reference.format != expectedFormat {
            throw XcircuiteCandidatePlanGenerationError.invalidArtifactReference(
                path: reference.path,
                reason: "artifact format \(reference.format.rawValue) does not match expected \(expectedFormat.rawValue)."
            )
        }
        let verifier = LocalArtifactVerifier()
        let integrity = verifier.verify(
            reference.reference,
            at: try reference.localLocator(),
            relativeTo: projectRoot
        )
        guard integrity.isVerified else {
            throw XcircuiteCandidatePlanGenerationError.artifactIntegrityFailed(
                path: reference.path,
                status: integrity.flowVerificationStatus,
                message: integrity.diagnosticMessage
            )
        }
        return reference
    }

    func identifier(_ rawValue: String) throws -> String {
        let allowedScalars = CharacterSet(
            charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"
        )
        let sanitizedScalars = rawValue.unicodeScalars.map { scalar in
            allowedScalars.contains(scalar)
                ? String(scalar)
                : "-"
        }
        let collapsed = sanitizedScalars.joined()
            .split(separator: "-")
            .joined(separator: "-")
        let trimmed = String(collapsed.prefix(120)).trimmingCharacters(in: CharacterSet(charactersIn: ".-_"))
        let value = trimmed.isEmpty ? "candidate-plan" : trimmed
        try FlowIdentifierValidator().validate(value, kind: .artifactID)
        return value
    }
}
