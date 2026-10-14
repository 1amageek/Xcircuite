import CircuiteFoundation
import DesignFlowKernel
import Foundation
import ToolQualification
@testable import Xcircuite

enum QualifiedToolFixtures {
    private struct ArtifactFixture: Sendable, Hashable {
        let binding: FlowArtifactBinding
        let data: Data
    }

    private struct EvidenceFixture: Sendable {
        let evidence: ToolEvidence
        let artifact: ArtifactFixture
    }

    private enum FixtureError: Error, LocalizedError {
        case duplicateAvailability(String)
        case evidenceBindingMismatch(String)
        case localAvailabilityRequired(String)
        case materializedIdentityMismatch(String)
        case temporaryArtifactCleanupFailed(path: String, primary: String?, cleanup: String)
        case temporaryArtifactConstructionFailed

        var errorDescription: String? {
            switch self {
            case .duplicateAvailability(let path):
                "Qualified tool fixtures produced conflicting artifacts at '\(path)'."
            case .evidenceBindingMismatch(let evidenceID):
                "Qualification evidence '\(evidenceID)' does not reference its exact retained binding."
            case .localAvailabilityRequired(let logicalID):
                "Qualified tool fixture '\(logicalID)' requires local artifact availability."
            case .materializedIdentityMismatch(let logicalID):
                "Materialized qualified tool fixture '\(logicalID)' does not match its content identity."
            case .temporaryArtifactCleanupFailed(let path, let primary, let cleanup):
                if let primary {
                    "Temporary artifact cleanup failed at '\(path)' after '\(primary)': \(cleanup)"
                } else {
                    "Temporary artifact cleanup failed at '\(path)': \(cleanup)"
                }
            case .temporaryArtifactConstructionFailed:
                "Temporary artifact construction completed without a binding or an error."
            }
        }
    }

    private static let checkedAt = Date(timeIntervalSince1970: 1_784_000_000)

    static func runtime(
        spec: XcircuiteFlowRuntimeSpec,
        qualificationLevels: [String: ToolQualificationLevel],
        projectRoot: URL
    ) async throws -> XcircuiteFlowRuntime {
        let bindings = try spec.makeUnqualifiedToolBindings()
        let qualifiedBindings = try await externallyQualifiedBindings(
            descriptors: bindings.descriptors,
            qualificationLevels: qualificationLevels,
            projectRoot: projectRoot
        )
        return try XcircuiteFlowRuntime(
            descriptors: qualifiedBindings.descriptors,
            healthResults: qualifiedBindings.healthResults,
            executors: try spec.executors.map {
                try $0.makeExecutor(projectRoot: projectRoot, toolchainProfile: spec.toolchainProfile)
            },
            workspaceStore: XcircuiteWorkspaceStore(projectRoot: projectRoot),
            toolchainProfile: spec.toolchainProfile
        )
    }

    static func runtime(
        spec: XcircuiteFlowRuntimeSpec,
        projectRoot: URL
    ) async throws -> XcircuiteFlowRuntime {
        let descriptors = try spec.makeUnqualifiedToolBindings().descriptors
        let levels = Dictionary(uniqueKeysWithValues: descriptors.map { descriptor in
            (descriptor.toolID, defaultQualificationLevel(for: descriptor.toolID))
        })
        return try await runtime(
            spec: spec,
            qualificationLevels: levels,
            projectRoot: projectRoot
        )
    }

    static func runtime(
        executors: [any FlowStageExecutor],
        descriptors: [ToolDescriptor],
        projectRoot: URL,
        qualificationLevels: [String: ToolQualificationLevel] = [:],
        toolchainProfile: XcircuiteFlowToolchainProfile? = nil
    ) async throws -> XcircuiteFlowRuntime {
        let levels = Dictionary(uniqueKeysWithValues: descriptors.map { descriptor in
            (
                descriptor.toolID,
                qualificationLevels[descriptor.toolID]
                    ?? defaultQualificationLevel(for: descriptor.toolID)
            )
        })
        let bindings = try await externallyQualifiedBindings(
            descriptors: descriptors,
            qualificationLevels: levels,
            projectRoot: projectRoot
        )
        return try XcircuiteFlowRuntime(
            descriptors: bindings.descriptors,
            healthResults: bindings.healthResults,
            executors: executors,
            workspaceStore: XcircuiteWorkspaceStore(projectRoot: projectRoot),
            toolchainProfile: toolchainProfile
        )
    }

    static func qualificationRecord(
        for descriptor: ToolDescriptor,
        level: ToolQualificationLevel,
        projectRoot: URL
    ) async throws -> ToolQualificationRecord {
        var qualifiedDescriptor = descriptor
        qualifiedDescriptor.trustProfile.level = level
        qualifiedDescriptor.trustProfile.evidence = evidenceSupporting(
            level: level,
            toolID: descriptor.toolID
        )
        if level >= .corpusChecked {
            qualifiedDescriptor.trustProfile.assessmentPolicyArtifact = try fixtureAssessment(toolID: descriptor.toolID).policy.binding.reference
        }
        try materializeEvidence(for: [qualifiedDescriptor], in: projectRoot)

        let healthResult = health(toolID: descriptor.toolID, level: level)
        let record = try await DefaultToolQualificationRecordIssuer().issue(
            recordID: "\(descriptor.toolID)-test-qualification-record",
            descriptor: qualifiedDescriptor,
            health: healthResult,
            issuer: try ProducerIdentity(
                kind: .engine,
                identifier: "tool-qualification-test-fixture",
                version: "1"
            ),
            reading: XcircuiteWorkspaceStore(projectRoot: projectRoot),
            issuedAt: checkedAt
        )
        let recordData = try record.canonicalData()
        let recordArtifact = try artifactFixture(
            logicalID: "\(descriptor.toolID)-qualification-record",
            relativePath: qualificationRecordPath(for: descriptor.toolID),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .evidence,
                format: .json
            ),
            data: recordData,
            producer: record.issuer
        )
        try materializeArtifacts([recordArtifact], in: projectRoot)
        return record
    }

    static func qualificationRecordReference(
        for descriptor: ToolDescriptor,
        level: ToolQualificationLevel,
        projectRoot: URL
    ) async throws -> FlowArtifactBinding {
        let record = try await qualificationRecord(
            for: descriptor,
            level: level,
            projectRoot: projectRoot
        )
        return try artifactFixture(
            logicalID: "\(descriptor.toolID)-qualification-record",
            relativePath: qualificationRecordPath(for: descriptor.toolID),
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .evidence,
                format: .json
            ),
            data: record.canonicalData(),
            producer: record.issuer
        ).binding
    }

    private static func qualificationRecordPath(for toolID: String) -> String {
        "qualification/test-fixtures/\(toolID)-record.json"
    }

    private static func externallyQualifiedBindings(
        descriptors: [ToolDescriptor],
        qualificationLevels: [String: ToolQualificationLevel],
        projectRoot: URL
    ) async throws -> XcircuiteFlowRuntimeToolBindings {
        var qualifiedDescriptors: [ToolDescriptor] = []
        var healthResults: [String: ToolHealthCheckResult] = [:]
        for descriptor in descriptors {
            guard let level = qualificationLevels[descriptor.toolID] else {
                qualifiedDescriptors.append(descriptor)
                healthResults[descriptor.toolID] = ToolHealthCheckResult(
                    toolID: descriptor.toolID,
                    status: .notChecked
                )
                continue
            }
            let record = try await qualificationRecord(
                for: descriptor,
                level: level,
                projectRoot: projectRoot
            )
            qualifiedDescriptors.append(record.descriptor)
            healthResults[descriptor.toolID] = record.health
        }
        return XcircuiteFlowRuntimeToolBindings(
            descriptors: qualifiedDescriptors,
            healthResults: healthResults
        )
    }

    private static func defaultQualificationLevel(
        for toolID: String
    ) -> ToolQualificationLevel {
        switch toolID {
        case "native-drc", "native-lvs", "post-layout-comparison":
            .corpusChecked
        default:
            .smokeChecked
        }
    }

    static func toolSpec(
        level: ToolQualificationLevel,
        toolID: String = "native-drc"
    ) -> XcircuiteFlowToolSpec {
        precondition(
            level != .productionEligible,
            "Production-eligible fixtures require retained process qualification evidence."
        )
        _ = toolID
        return XcircuiteFlowToolSpec()
    }

    static func health(
        toolID: String,
        level _: ToolQualificationLevel,
        status: ToolHealthStatus = .passed
    ) -> ToolHealthCheckResult {
        let evidence: [ToolEvidence]
        do {
            evidence = [try healthFixture(toolID: toolID).evidence]
        } catch {
            preconditionFailure("Invalid health qualification fixture: \(error)")
        }
        return ToolHealthCheckResult(
            toolID: toolID,
            status: status,
            evidence: evidence
        )
    }

    static func evidenceSupporting(
        level: ToolQualificationLevel,
        toolID: String
    ) -> [ToolEvidence] {
        fixtures(level: level, toolID: toolID).map(\.evidence)
    }

    static func materializeEvidence(
        for descriptors: [ToolDescriptor],
        in projectRoot: URL
    ) throws {
        for descriptor in descriptors {
            let fixtures = try makeFixtures(
                level: descriptor.trustProfile.level,
                toolID: descriptor.toolID
            ) + [try healthFixture(toolID: descriptor.toolID)]
            var artifacts = fixtures.map(\.artifact)
            let issuer = try qualificationIssuer(toolID: descriptor.toolID)
            for name in ["input", "output", "primary-output", "oracle-output", "health-output"] {
                artifacts.append(try supportingArtifact(
                    toolID: descriptor.toolID,
                    name: name,
                    producer: issuer
                ))
            }
            if descriptor.trustProfile.level >= .corpusChecked {
                artifacts += try fixtureAssessment(toolID: descriptor.toolID).artifacts
                artifacts += [try supportingArtifact(toolID: descriptor.toolID, name: "tool-executable", producer: issuer),
                    try caseExecutionArtifact(toolID: descriptor.toolID, oracle: false)]
            }
            if descriptor.trustProfile.level >= .oracleChecked {
                artifacts += [try supportingArtifact(toolID: descriptor.toolID, name: "oracle-executable", producer: issuer),
                    try caseExecutionArtifact(toolID: descriptor.toolID, oracle: true)]
            }
            try materializeArtifacts(artifacts, in: projectRoot)
        }
    }

    private static func fixtures(
        level: ToolQualificationLevel,
        toolID: String
    ) -> [EvidenceFixture] {
        do {
            return try makeFixtures(level: level, toolID: toolID)
        } catch {
            preconditionFailure("Invalid qualified tool fixture: \(error)")
        }
    }

    private static func makeFixtures(
        level: ToolQualificationLevel,
        toolID: String
    ) throws -> [EvidenceFixture] {
        switch level {
        case .unknown:
            return []
        case .smokeChecked:
            return [try smokeFixture(toolID: toolID)]
        case .corpusChecked:
            return [try corpusFixture(toolID: toolID)]
        case .oracleChecked:
            return [
                try corpusFixture(toolID: toolID),
                try oracleFixture(toolID: toolID),
            ]
        case .productionEligible:
            preconditionFailure(
                "Production-eligible fixtures require retained process qualification evidence."
            )
        }
    }

    private static func smokeFixture(toolID: String) throws -> EvidenceFixture {
        let issuer = try qualificationIssuer(toolID: toolID)
        let result = ToolSmokeQualificationResult(
            resultID: "\(toolID)-smoke",
            qualificationID: "\(toolID)-qualification",
            toolID: toolID,
            issuer: issuer,
            inputArtifacts: [try supportingArtifact(
                toolID: toolID,
                name: "input",
                producer: issuer
            ).binding.reference],
            outputArtifacts: [try supportingArtifact(
                toolID: toolID,
                name: "output",
                producer: issuer
            ).binding.reference],
            checkedAt: checkedAt
        )
        return try evidenceFixture(
            evidenceID: result.resultID,
            toolID: toolID,
            kind: .smoke,
            data: result.canonicalData(),
            issuer: issuer
        )
    }

    private static func corpusFixture(toolID: String) throws -> EvidenceFixture {
        let issuer = try qualificationIssuer(toolID: toolID)
        let assessment = try fixtureAssessment(toolID: toolID)
        let original = try caseExecutionArtifact(toolID: toolID, oracle: false).binding.reference
        let result = ToolCorpusQualificationResult(
            resultID: "\(toolID)-corpus",
            qualificationID: "\(toolID)-qualification",
            toolID: toolID,
            scope: try qualificationScope(toolID: toolID),
            issuer: issuer,
            inputArtifacts: assessment.inputs,
            outputArtifacts: [try supportingArtifact(
                toolID: toolID,
                name: "output",
                producer: issuer
            ).binding.reference, original],
            cases: [ToolQualificationCaseOutcome(
                caseID: "fixture-case",
                originalExecutionArtifact: original,
                coverageTags: ["fixture"],
                comparisons: [ToolQualificationMetricComparison(
                    metricID: "pass",
                    observed: 1,
                    expected: 1,
                    criterionArtifact: assessment.criterion.binding.reference
                )]
            )],
            checkedAt: checkedAt
        )
        return try evidenceFixture(
            evidenceID: result.resultID,
            toolID: toolID,
            kind: .corpus,
            data: result.canonicalData(),
            issuer: issuer
        )
    }

    private static func oracleFixture(toolID: String) throws -> EvidenceFixture {
        let assessment = try fixtureAssessment(toolID: toolID)
        let issuer = try qualificationIssuer(toolID: toolID)
        let outcome = ToolQualificationCaseOutcome(
            caseID: "fixture-case",
            originalExecutionArtifact: try caseExecutionArtifact(toolID: toolID, oracle: false).binding.reference,
            coverageTags: ["fixture"],
            comparisons: [ToolQualificationMetricComparison(
                metricID: "pass",
                observed: 1,
                expected: 1,
                criterionArtifact: assessment.criterion.binding.reference
            )]
        )
        let oracleOutcome = ToolQualificationCaseOutcome(caseID: outcome.caseID,
            originalExecutionArtifact: try caseExecutionArtifact(toolID: toolID, oracle: true).binding.reference,
            coverageTags: outcome.coverageTags, comparisons: outcome.comparisons)
        let result = ToolOracleQualificationResult(
            resultID: "\(toolID)-oracle",
            qualificationID: "\(toolID)-qualification",
            primaryToolID: toolID,
            oracleToolID: "\(toolID)-oracle-tool",
            scope: try qualificationScope(toolID: toolID),
            issuer: issuer,
            inputArtifacts: assessment.inputs,
            primaryOutputArtifacts: [try supportingArtifact(
                toolID: toolID,
                name: "primary-output",
                producer: issuer
            ).binding.reference, outcome.originalExecutionArtifact],
            oracleOutputArtifacts: [try supportingArtifact(
                toolID: toolID,
                name: "oracle-output",
                producer: issuer
            ).binding.reference, oracleOutcome.originalExecutionArtifact],
            cases: [ToolOracleCaseComparison(
                caseID: "fixture-case",
                primary: outcome,
                oracle: oracleOutcome,
                agreementComparisons: [ToolOracleMetricComparison(
                    metricID: "pass",
                    primaryObserved: 1,
                    oracleObserved: 1,
                    criterionArtifact: assessment.agreement.binding.reference
                )]
            )],
            checkedAt: checkedAt
        )
        return try evidenceFixture(
            evidenceID: result.resultID,
            toolID: toolID,
            kind: .oracle,
            data: result.canonicalData(),
            issuer: issuer
        )
    }

    private static func healthFixture(toolID: String) throws -> EvidenceFixture {
        let issuer = try qualificationIssuer(toolID: toolID)
        let result = ToolHealthQualificationResult(
            resultID: "\(toolID)-health-check",
            qualificationID: "\(toolID)-qualification",
            toolID: toolID,
            scope: try qualificationScope(toolID: toolID),
            issuer: issuer,
            inputArtifacts: [try supportingArtifact(
                toolID: toolID,
                name: "input",
                producer: issuer
            ).binding.reference],
            outputArtifacts: [try supportingArtifact(
                toolID: toolID,
                name: "health-output",
                producer: issuer
            ).binding.reference],
            checkedAt: checkedAt
        )
        return try evidenceFixture(
            evidenceID: result.resultID,
            toolID: toolID,
            kind: .healthCheck,
            data: result.canonicalData(),
            issuer: issuer
        )
    }

    private static func evidenceFixture(
        evidenceID: String,
        toolID: String,
        kind: ToolEvidenceKind,
        data: Data,
        issuer: ProducerIdentity
    ) throws -> EvidenceFixture {
        let artifact = try qualificationArtifact(
            toolID: toolID,
            kind: kind,
            data: data,
            producer: issuer
        )
        let evidence = ToolEvidence(
            evidenceID: evidenceID,
            kind: kind,
            artifact: artifact.binding.reference,
            checkedAt: checkedAt
        )
        guard evidence.artifact == artifact.binding.reference else {
            throw FixtureError.evidenceBindingMismatch(evidenceID)
        }
        return EvidenceFixture(
            evidence: evidence,
            artifact: artifact
        )
    }

    private static func qualificationArtifact(
        toolID: String,
        kind: ToolEvidenceKind,
        data: Data,
        producer: ProducerIdentity
    ) throws -> ArtifactFixture {
        try artifactFixture(
            logicalID: "\(toolID)-\(kind.rawValue)-evidence",
            relativePath: "qualification/test-fixtures/\(toolID)-\(kind.rawValue).json",
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .evidence,
                format: .json
            ),
            data: data,
            producer: producer
        )
    }

    private static func supportingArtifact(
        toolID: String,
        name: String,
        producer: ProducerIdentity
    ) throws -> ArtifactFixture {
        let data = Data("\(toolID):\(name)".utf8)
        return try artifactFixture(
            logicalID: "\(toolID)-\(name)",
            relativePath: "qualification/test-fixtures/\(toolID)-\(name).json",
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .evidence,
                format: .json
            ),
            data: data,
            producer: producer
        )
    }

    // These independent fixed criteria exercise protocol intake only, never host production qualification.
    private struct FixtureAssessment {
        let definition: ArtifactFixture
        let criterion: ArtifactFixture
        let agreement: ArtifactFixture
        let policy: ArtifactFixture
        let artifacts: [ArtifactFixture]
        let inputs: [ArtifactReference]
    }

    private static func fixtureAssessment(toolID: String) throws -> FixtureAssessment {
        let issuer = try qualificationIssuer(toolID: toolID)
        let domain = try supportingArtifact(toolID: toolID, name: "fixture-metric-domain", producer: issuer)
        let requirement = try supportingArtifact(toolID: toolID, name: "fixture-fixed-requirement", producer: issuer)
        func retained(_ name: String, _ data: Data) throws -> ArtifactFixture {
            try artifactFixture(logicalID: "\(toolID)-\(name)",
                relativePath: "qualification/test-fixtures/\(toolID)-\(name).json",
                descriptor: .init(role: .input, kind: .evidence, format: .json), data: data, producer: issuer)
        }
        let definition = try retained("fixture-definition", ToolQualificationMetricDefinition(
            metricID: "pass", unitID: "fixture-scalar", extractionID: "fixture-fixed-observation",
            domainArtifact: domain.binding.reference).canonicalData())
        let criterion = try retained("fixture-criterion", ToolQualificationMetricCriterion(
            purpose: .implementationCorrelation, metricDefinitionArtifact: definition.binding.reference,
            requirementArtifact: requirement.binding.reference, referenceValue: 1,
            comparisonRule: .absolute(maximumError: 0)).canonicalData())
        let agreement = try retained("fixture-agreement", ToolQualificationMetricCriterion(
            purpose: .implementationCorrelation, metricDefinitionArtifact: definition.binding.reference,
            requirementArtifact: requirement.binding.reference, referenceValue: nil,
            comparisonRule: .absolute(maximumError: 0)).canonicalData())
        let originalInput = try supportingArtifact(toolID: toolID, name: "input", producer: issuer).binding.reference
        let policy = try retained("fixture-policy", ToolQualificationAssessmentPolicy(
            policyID: "fixture-fixed-policy", requirements: [.init(caseID: "fixture-case", metricID: "pass",
                inputArtifacts: [originalInput], phaseIDs: ["fixture"], metricDefinitionArtifact: definition.binding.reference,
                applicability: .primaryAndOracle, primaryCriterionArtifact: criterion.binding.reference,
                oracleCriterionArtifact: criterion.binding.reference, agreementCriterionArtifact: agreement.binding.reference)]).canonicalData())
        let artifacts = [domain, requirement, definition, criterion, agreement, policy]
        return FixtureAssessment(definition: definition, criterion: criterion, agreement: agreement,
            policy: policy, artifacts: artifacts, inputs: [originalInput] + artifacts.map(\.binding.reference))
    }

    private static func caseExecutionArtifact(toolID: String, oracle: Bool) throws -> ArtifactFixture {
        let issuer = try qualificationIssuer(toolID: toolID)
        let name = oracle ? "oracle-original" : "primary-original"
        let producer = try ProducerIdentity(kind: .engine,
            identifier: oracle ? "\(toolID)-oracle-tool" : toolID, version: "1")
        // This model-free protocol fixture supplies no device-model coverage.
        let execution = ToolQualificationCaseExecution(caseID: "fixture-case", executionID: "\(toolID)-\(name)",
            producer: producer,
            executableArtifact: try supportingArtifact(toolID: toolID,
                name: oracle ? "oracle-executable" : "tool-executable", producer: issuer).binding.reference,
            inputArtifacts: [try supportingArtifact(toolID: toolID, name: "input", producer: issuer).binding.reference],
            phaseIDs: ["fixture"], metricPhaseIDs: ["pass": ["fixture"]],
            metricDefinitionArtifacts: ["pass": try fixtureAssessment(toolID: toolID).definition.binding.reference],
            modelReceiptArtifacts: [], observedMetrics: ["pass": 1])
        return try artifactFixture(logicalID: "\(toolID)-\(name)",
            relativePath: "qualification/test-fixtures/\(toolID)-\(name).json",
            descriptor: .init(role: .output, kind: .evidence, format: .json),
            data: execution.canonicalData(), producer: producer)
    }

    private static func artifactFixture(
        logicalID: String,
        relativePath: String,
        descriptor: ArtifactDescriptor,
        data: Data,
        producer: ProducerIdentity?
    ) throws -> ArtifactFixture {
        let temporaryRoot = FileManager.default.temporaryDirectory.appending(
            path: "QualifiedToolFixtures-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        let temporaryURL = temporaryRoot.appending(path: "artifact")
        var binding: FlowArtifactBinding?
        var primaryError: (any Error)?
        do {
            try FileManager.default.createDirectory(
                at: temporaryRoot,
                withIntermediateDirectories: true
            )
            try data.write(to: temporaryURL, options: .atomic)
            let fingerprint = try LocalFileFingerprinter().fingerprint(fileAt: temporaryURL)
            let reference = try ArtifactReference(
                digest: fingerprint.digest,
                byteCount: fingerprint.byteCount,
                descriptor: descriptor
            )
            binding = try FlowArtifactBinding(
                logicalID: logicalID,
                reference: reference,
                availability: .local(
                    artifactID: reference.id,
                    rootID: XcircuiteWorkspaceStore.workspaceArtifactRootID,
                    relativePath: try artifactRelativePath(relativePath)
                ),
                producer: producer
            )
        } catch {
            primaryError = error
        }

        var cleanupError: (any Error)?
        if FileManager.default.fileExists(atPath: temporaryRoot.path(percentEncoded: false)) {
            do {
                try FileManager.default.removeItem(at: temporaryRoot)
            } catch {
                cleanupError = error
            }
        }
        if let cleanupError {
            throw FixtureError.temporaryArtifactCleanupFailed(
                path: temporaryRoot.path(percentEncoded: false),
                primary: primaryError.map { String(describing: $0) },
                cleanup: String(describing: cleanupError)
            )
        }
        if let primaryError {
            throw primaryError
        }
        guard let binding else {
            throw FixtureError.temporaryArtifactConstructionFailed
        }
        return ArtifactFixture(binding: binding, data: data)
    }

    private static func materializeArtifacts(
        _ artifacts: [ArtifactFixture],
        in projectRoot: URL
    ) throws {
        guard !artifacts.isEmpty else {
            return
        }
        let normalizedRoot = projectRoot.standardizedFileURL
        let layout = XcircuiteWorkspaceLayout(projectRoot: normalizedRoot)
        try FileManager.default.createDirectory(
            at: layout.workspaceURL,
            withIntermediateDirectories: true
        )

        var artifactsByPath: [ArtifactRelativePath: ArtifactFixture] = [:]
        for artifact in artifacts {
            guard case .local(_, let rootID, let relativePath) = artifact.binding.availability,
                  rootID == XcircuiteWorkspaceStore.workspaceArtifactRootID else {
                throw FixtureError.localAvailabilityRequired(artifact.binding.logicalID)
            }
            if let existing = artifactsByPath[relativePath], existing != artifact {
                throw FixtureError.duplicateAvailability(relativePath.stringValue)
            }
            artifactsByPath[relativePath] = artifact
        }

        let lockURL = layout.workspaceURL.appending(path: ".workspace.lock")
        try XcircuiteWorkspaceFileLock.withExclusiveLock(at: lockURL) {
            let coordinator = XcircuiteWorkspaceTransactionCoordinator(
                projectRoot: normalizedRoot,
                workspaceRoot: layout.workspaceURL,
                fileManager: .default
            )
            try coordinator.recoverPendingTransactions()

            var manifest: XcircuiteProjectManifest
            if FileManager.default.fileExists(atPath: layout.manifestURL.path(percentEncoded: false)) {
                manifest = try JSONDecoder().decode(
                    XcircuiteProjectManifest.self,
                    from: Data(contentsOf: layout.manifestURL, options: [.mappedIfSafe])
                )
            } else {
                let displayName = normalizedRoot.lastPathComponent.isEmpty
                    ? "Untitled"
                    : normalizedRoot.lastPathComponent
                manifest = XcircuiteProjectManifest.makeDefault(displayName: displayName)
            }

            for (relativePath, artifact) in artifactsByPath {
                manifest.files.removeAll { existing in
                    guard case .local(_, let rootID, let existingPath) = existing.availability else {
                        return false
                    }
                    return rootID == XcircuiteWorkspaceStore.workspaceArtifactRootID
                        && existingPath == relativePath
                }
                manifest.files.append(artifact.binding)
            }
            manifest.files.sort {
                ($0.path, $0.logicalID, $0.reference.id.description)
                    < ($1.path, $1.logicalID, $1.reference.id.description)
            }
            try manifest.validate()

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            var operations = artifactsByPath
                .map { relativePath, artifact in
                    XcircuiteWorkspaceTransaction.Operation(
                        projectRelativePath: relativePath.stringValue,
                        content: artifact.data
                    )
                }
                .sorted { $0.projectRelativePath < $1.projectRelativePath }
            operations.append(XcircuiteWorkspaceTransaction.Operation(
                projectRelativePath: ".xcircuite/\(XcircuiteWorkspaceLayout.manifestFileName)",
                content: try encoder.encode(manifest)
            ))
            try coordinator.commit(operations, fault: nil)
        }

        for (relativePath, artifact) in artifactsByPath {
            let url = try layout.url(forProjectRelativePath: relativePath.stringValue)
            let fingerprint = try LocalFileFingerprinter().fingerprint(fileAt: url)
            guard fingerprint.digest == artifact.binding.reference.digest,
                  fingerprint.byteCount == artifact.binding.reference.byteCount else {
                throw FixtureError.materializedIdentityMismatch(artifact.binding.logicalID)
            }
        }
    }

    private static func artifactRelativePath(_ path: String) throws -> ArtifactRelativePath {
        try XcircuiteWorkspaceLayout.validateProjectRelativePath(path)
        return try ArtifactRelativePath(
            segments: path.split(separator: "/").map(String.init)
        )
    }

    private static func qualificationIssuer(toolID: String) throws -> ProducerIdentity {
        try ProducerIdentity(
            kind: .engine,
            identifier: "\(toolID)-qualification-fixture",
            version: "1"
        )
    }

    static func qualificationScope(toolID: String) throws -> ToolQualificationScope {
        let issuer = try qualificationIssuer(toolID: toolID)
        return ToolQualificationScope(
            implementationID: toolID,
            toolVersion: "1",
            binaryDigest: try supportingArtifact(toolID: toolID, name: "tool-executable", producer: issuer).binding.digest.hexadecimalValue,
            algorithmVersion: "fixture-v1",
            processProfileID: "fixture-process",
            processProfileDigest: String(repeating: "2", count: 64),
            deckDigest: String(repeating: "3", count: 64),
            pdkID: "fixture-pdk",
            pdkDigest: String(repeating: "4", count: 64),
            oracle: ToolOracleQualificationScope(
                implementationID: "\(toolID)-oracle-tool",
                version: "1",
                binaryDigest: try supportingArtifact(toolID: toolID, name: "oracle-executable", producer: issuer).binding.digest.hexadecimalValue
            ),
            assessmentPolicyArtifact: try fixtureAssessment(toolID: toolID).policy.binding.reference
        )
    }
}
