import CircuiteFoundation
import DesignFlowKernel
import DRCEngine
import Foundation
import LVSEngine
import PEXEngine

struct StageArtifactManifestCoverageGateBuilder: Sendable {
    private let pathBoundary = ProjectPathBoundary()

    func drcGate(
        manifestURL: URL?,
        artifacts: [FlowArtifactBinding],
        projectRoot: URL,
        expectedProducer: ProducerIdentity
    ) -> FlowGateResult {
        let coverageGate = foundationManifestGate(
            gateID: "drc-artifacts",
            manifestURL: manifestURL,
            artifacts: artifacts,
            projectRoot: projectRoot
        ) { data in
            let manifest = try JSONDecoder().decode(DRCArtifactManifest.self, from: data)
            guard manifest.schemaVersion == DRCArtifactManifest.currentSchemaVersion else {
                throw XcircuiteRuntimeError.invalidInputReference(
                    "DRC artifact manifest schemaVersion must be \(DRCArtifactManifest.currentSchemaVersion)."
                )
            }
            return manifest.outputs.map { record in
                ManifestOutputRecord(
                    id: record.id,
                    kind: record.kind.rawValue,
                    path: record.path,
                    byteCount: record.byteCount.map(Int64.init),
                    sha256: record.sha256
                )
            }
        }
        return producerGate(
            coverageGate,
            manifestURL: manifestURL,
            expectedProducer: expectedProducer,
            projectRoot: projectRoot,
            decodeProducer: { try JSONDecoder().decode(DRCArtifactManifest.self, from: $0).producer }
        )
    }

    func lvsGate(
        manifestURL: URL?,
        artifacts: [FlowArtifactBinding],
        projectRoot: URL,
        expectedProducer: ProducerIdentity
    ) -> FlowGateResult {
        let coverageGate = foundationManifestGate(
            gateID: "lvs-artifacts",
            manifestURL: manifestURL,
            artifacts: artifacts,
            projectRoot: projectRoot
        ) { data in
            let manifest = try JSONDecoder().decode(LVSArtifactManifest.self, from: data)
            return manifest.outputs.map { record in
                ManifestOutputRecord(
                    id: record.id,
                    kind: record.kind.rawValue,
                    path: record.path,
                    byteCount: record.byteCount.map(Int64.init),
                    sha256: record.sha256
                )
            }
        }
        guard let manifestURL,
              pathBoundary.contains(manifestURL, projectRoot: projectRoot) else {
            return producerGate(
                coverageGate,
                manifestURL: manifestURL,
                expectedProducer: expectedProducer,
                projectRoot: projectRoot,
                decodeProducer: { try JSONDecoder().decode(LVSArtifactManifest.self, from: $0).producer }
            )
        }

        let manifest: LVSArtifactManifest
        do {
            manifest = try JSONDecoder().decode(
                LVSArtifactManifest.self,
                from: Data(contentsOf: manifestURL)
            )
        } catch {
            return coverageGate
        }

        let diagnostics = coverageGate.diagnostics + currentLVSSchemaDiagnostics(
            manifest: manifest,
            manifestURL: manifestURL,
            artifacts: artifacts,
            projectRoot: projectRoot
        )
        let schemaGate = FlowGateResult(
            gateID: coverageGate.gateID,
            status: diagnostics.isEmpty ? .passed : .failed,
            diagnostics: diagnostics
        )
        return producerGate(
            schemaGate,
            manifestURL: manifestURL,
            expectedProducer: expectedProducer,
            projectRoot: projectRoot,
            decodeProducer: { try JSONDecoder().decode(LVSArtifactManifest.self, from: $0).producer }
        )
    }

    private func producerGate(
        _ gate: FlowGateResult,
        manifestURL: URL?,
        expectedProducer: ProducerIdentity,
        projectRoot: URL,
        decodeProducer: (Data) throws -> ProducerIdentity
    ) -> FlowGateResult {
        guard let manifestURL,
              pathBoundary.contains(manifestURL, projectRoot: projectRoot) else {
            return gate
        }
        let actualProducer: ProducerIdentity
        do {
            actualProducer = try decodeProducer(Data(contentsOf: manifestURL))
        } catch {
            return gate
        }
        guard actualProducer != expectedProducer else {
            return gate
        }
        let diagnostic = FlowDiagnostic(
            severity: .error,
            code: "ARTIFACT_MANIFEST_PRODUCER_MISMATCH",
            message: "Artifact manifest producer does not match the execution result producer."
        )
        return FlowGateResult(
            gateID: gate.gateID,
            status: .failed,
            diagnostics: gate.diagnostics + [diagnostic]
        )
    }

    func pexGate(
        manifestURL: URL,
        artifacts: [FlowArtifactBinding],
        projectRoot: URL
    ) -> FlowGateResult {
        foundationManifestGate(
            gateID: "pex-flow-artifacts",
            manifestURL: manifestURL,
            artifacts: artifacts,
            projectRoot: projectRoot
        ) { data in
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let manifest = try decoder.decode(PEXArtifactManifest.self, from: data)
            let records: [PEXArtifactRecord] = manifest[keyPath: \.artifacts]
            return records
                .filter { $0.availability == .available }
                .map { record in
                    ManifestOutputRecord(
                        id: record.id.rawValue,
                        kind: record.descriptor.kind.rawValue,
                        path: record.relativePath.stringValue,
                        byteCount: record.reference.flatMap { Int64(exactly: $0.byteCount) },
                        sha256: record.reference?.digest.hexadecimalValue,
                        reference: record.reference,
                        producer: record.producer
                    )
                }
        }
    }

    private func foundationManifestGate(
        gateID: String,
        manifestURL: URL?,
        artifacts: [FlowArtifactBinding],
        projectRoot: URL,
        decodeOutputs: (Data) throws -> [ManifestOutputRecord]
    ) -> FlowGateResult {
        guard let manifestURL else {
            return failedGate(
                gateID: gateID,
                code: "ARTIFACT_MANIFEST_MISSING",
                message: "Stage did not provide an artifact manifest URL."
            )
        }
        guard pathBoundary.contains(manifestURL, projectRoot: projectRoot) else {
            return failedGate(
                gateID: gateID,
                code: "ARTIFACT_MANIFEST_INVALID_PATH",
                message: "Stage artifact manifest path escapes the project root."
            )
        }

        let outputs: [ManifestOutputRecord]
        do {
            outputs = try decodeOutputs(Data(contentsOf: manifestURL))
        } catch {
            return failedGate(
                gateID: gateID,
                code: "ARTIFACT_MANIFEST_UNREADABLE",
                message: "Stage artifact manifest could not be decoded: \(error.localizedDescription)"
            )
        }

        let artifactsByPath = Dictionary(grouping: artifacts, by: \.path)
        let duplicateDiagnostics = artifactsByPath.keys.sorted().compactMap { path -> FlowDiagnostic? in
            guard let matches = artifactsByPath[path], matches.count > 1 else {
                return nil
            }
            if let first = matches.first,
               Set(matches.map(\.logicalID)).count == matches.count,
               matches.allSatisfy({ $0.availability == first.availability
                   && $0.reference.id == first.reference.id && $0.producer == first.producer }) {
                return nil
            }
            let artifactIDs = matches.map(\.artifactID).sorted().joined(separator: ",")
            return FlowDiagnostic(
                severity: .error,
                code: "ARTIFACT_MANIFEST_DUPLICATE_FLOW_ARTIFACT_PATH",
                message: "FlowStageResult.artifacts contains duplicate artifact paths. path=\(path) artifactIDs=\(artifactIDs)"
            )
        }
        var outputDiagnostics: [FlowDiagnostic] = []
        for output in outputs {
            guard let expectedPath = projectRelativePath(
                for: output,
                manifestURL: manifestURL,
                projectRoot: projectRoot
            ) else {
                outputDiagnostics.append(FlowDiagnostic(
                    severity: .error,
                    code: "ARTIFACT_MANIFEST_INVALID_PATH",
                    message: "Artifact manifest output path escapes the project. id=\(output.id) path=\(output.path)"
                ))
                continue
            }
            let pathMatches = artifactsByPath[expectedPath] ?? []
            func unindexed() -> FlowDiagnostic {
                FlowDiagnostic(
                    severity: .error,
                    code: "ARTIFACT_MANIFEST_OUTPUT_NOT_INDEXED",
                    message: "Artifact manifest output is not indexed in FlowStageResult.artifacts. id=\(output.id) kind=\(output.kind) path=\(expectedPath)"
                )
            }
            guard let artifact = pathMatches.first(where: {
                output.reference == nil || $0.logicalID == output.id
            }) else {
                outputDiagnostics.append(unindexed())
                continue
            }
            let priorCount = outputDiagnostics.count
            if let byteCount = output.byteCount,
               byteCount < 0 || artifact.byteCount != UInt64(byteCount) {
                outputDiagnostics.append(FlowDiagnostic(
                    severity: .error,
                    code: "ARTIFACT_MANIFEST_BYTE_COUNT_MISMATCH",
                    message: "Artifact byte count differs from the engine manifest. id=\(output.id) path=\(expectedPath) manifestByteCount=\(byteCount) flowByteCount=\(artifact.byteCount)"
                ))
            }
            if let sha256 = output.sha256,
               artifact.digest.algorithm != .sha256
                || artifact.digest.hexadecimalValue != sha256 {
                outputDiagnostics.append(FlowDiagnostic(
                    severity: .error,
                    code: "ARTIFACT_MANIFEST_SHA256_MISMATCH",
                    message: "Artifact SHA-256 differs from the engine manifest. id=\(output.id) path=\(expectedPath) manifestSHA256=\(sha256) flowSHA256=\(artifact.digest.hexadecimalValue)"
                ))
            }
            if outputDiagnostics.count == priorCount, let reference = output.reference,
               artifact.reference != reference || artifact.producer != output.producer {
                outputDiagnostics.append(unindexed())
            }
        }
        let diagnostics = duplicateDiagnostics + outputDiagnostics
        return FlowGateResult(
            gateID: gateID,
            status: diagnostics.isEmpty ? .passed : .failed,
            diagnostics: diagnostics
        )
    }

    private func failedGate(
        gateID: String,
        code: String,
        message: String
    ) -> FlowGateResult {
        FlowGateResult(
            gateID: gateID,
            status: .failed,
            diagnostics: [
                FlowDiagnostic(severity: .error, code: code, message: message),
            ]
        )
    }

    private func projectRelativePath(
        for output: ManifestOutputRecord,
        manifestURL: URL,
        projectRoot: URL
    ) -> String? {
        let outputURL: URL
        if output.path.hasPrefix("/") {
            outputURL = URL(filePath: output.path)
        } else {
            outputURL = manifestURL.deletingLastPathComponent().appending(path: output.path)
        }

        return pathBoundary.relativePathIfContained(for: outputURL, projectRoot: projectRoot)
    }

    private func currentLVSSchemaDiagnostics(
        manifest: LVSArtifactManifest,
        manifestURL: URL,
        artifacts: [FlowArtifactBinding],
        projectRoot: URL
    ) -> [FlowDiagnostic] {
        var diagnostics: [FlowDiagnostic] = []
        guard manifest.schemaVersion == LVSArtifactManifest.currentSchemaVersion else {
            return [lvsDiagnostic(
                code: "LVS_ARTIFACT_MANIFEST_SCHEMA_UNSUPPORTED",
                message: "LVS artifact coverage requires manifest schemaVersion \(LVSArtifactManifest.currentSchemaVersion); found \(manifest.schemaVersion)."
            )]
        }

        diagnostics.append(contentsOf: lvsRequiredOutputDiagnostics(
            manifest: manifest,
            manifestURL: manifestURL,
            artifacts: artifacts,
            projectRoot: projectRoot
        ))
        diagnostics.append(contentsOf: lvsContractDiagnostics(manifest: manifest))
        diagnostics.append(contentsOf: lvsSummaryLineageDiagnostics(
            manifest: manifest,
            manifestURL: manifestURL,
            artifacts: artifacts,
            projectRoot: projectRoot
        ))
        diagnostics.append(contentsOf: lvsOptionalArtifactLineageDiagnostics(
            manifest: manifest,
            manifestURL: manifestURL,
            artifacts: artifacts,
            projectRoot: projectRoot
        ))
        return diagnostics
    }

    private func lvsRequiredOutputDiagnostics(
        manifest: LVSArtifactManifest,
        manifestURL: URL,
        artifacts: [FlowArtifactBinding],
        projectRoot: URL
    ) -> [FlowDiagnostic] {
        let requirements: [(id: String, kind: LVSArtifactRecord.Kind, flowArtifactID: String?)] = [
            ("report", .report, nil),
            ("manifest", .manifest, nil),
            ("lvs-correspondence", .correspondence, "lvs-correspondence"),
        ]
        var diagnostics: [FlowDiagnostic] = []
        for requirement in requirements {
            let matches = manifest.outputs.filter {
                $0.id == requirement.id && $0.kind == requirement.kind
            }
            guard matches.count == 1, let output = matches.first else {
                diagnostics.append(lvsDiagnostic(
                    code: "LVS_ARTIFACT_MANIFEST_REQUIRED_OUTPUT_INVALID",
                    message: "LVS manifest schema \(LVSArtifactManifest.currentSchemaVersion) requires exactly one output id=\(requirement.id) kind=\(requirement.kind.rawValue); found \(matches.count)."
                ))
                continue
            }
            guard let artifact = indexedArtifact(
                for: output,
                manifestURL: manifestURL,
                artifacts: artifacts,
                projectRoot: projectRoot
            ) else {
                continue
            }
            if let flowArtifactID = requirement.flowArtifactID,
               artifact.artifactID != flowArtifactID {
                diagnostics.append(lvsDiagnostic(
                    code: "LVS_ARTIFACT_STABLE_ID_MISMATCH",
                    message: "LVS output \(requirement.id) must be indexed with stable artifactID \(flowArtifactID); found \(artifact.artifactID)."
                ))
            }
            if requirement.kind != .manifest {
                if (output.byteCount ?? 0) <= 0 {
                    diagnostics.append(lvsDiagnostic(
                        code: "LVS_ARTIFACT_MANIFEST_BYTE_COUNT_MISSING",
                        message: "LVS manifest output \(requirement.id) must retain a positive byte count."
                    ))
                }
                if (output.sha256 ?? "").isEmpty {
                    diagnostics.append(lvsDiagnostic(
                        code: "LVS_ARTIFACT_MANIFEST_SHA256_MISSING",
                        message: "LVS manifest output \(requirement.id) must retain a SHA-256 digest."
                    ))
                }
            }
        }
        return diagnostics
    }

    private func lvsContractDiagnostics(
        manifest: LVSArtifactManifest
    ) -> [FlowDiagnostic] {
        var diagnostics: [FlowDiagnostic] = []
        let executionStatus = manifest.executionStatus
        let verdict = manifest.verdict
        let readiness = manifest.readiness
        let blockingReasons = manifest.blockingReasons
        let blocked = executionStatus != .completed || verdict == .blocked || readiness == .blocked
        if blocked {
            if verdict != .blocked || readiness != .blocked || blockingReasons.isEmpty {
                diagnostics.append(lvsDiagnostic(
                    code: "LVS_ARTIFACT_MANIFEST_READINESS_INVALID",
                    message: "A non-completed or blocked LVS result must retain blocked verdict/readiness and at least one blocking reason."
                ))
            }
        } else if !blockingReasons.isEmpty {
            diagnostics.append(lvsDiagnostic(
                code: "LVS_ARTIFACT_MANIFEST_READINESS_INVALID",
                message: "A ready LVS result cannot retain blocking reasons."
            ))
        }
        return diagnostics
    }

    private func lvsSummaryLineageDiagnostics(
        manifest: LVSArtifactManifest,
        manifestURL: URL,
        artifacts: [FlowArtifactBinding],
        projectRoot: URL
    ) -> [FlowDiagnostic] {
        let summaryArtifacts = artifacts.filter { $0.artifactID == "lvs-summary" }
        guard summaryArtifacts.count == 1, let summaryArtifact = summaryArtifacts.first else {
            return [lvsDiagnostic(
                code: "LVS_SUMMARY_ARTIFACT_REQUIRED",
                message: "The current LVS manifest requires exactly one indexed lvs-summary artifact; found \(summaryArtifacts.count)."
            )]
        }
        guard let summaryURL = containedArtifactURL(
            for: summaryArtifact,
            projectRoot: projectRoot
        ) else {
            return [lvsDiagnostic(
                code: "LVS_SUMMARY_ARTIFACT_INVALID_PATH",
                message: "The indexed LVS summary path escapes the project root."
            )]
        }

        let summary: LVSRunSummaryReport
        do {
            summary = try JSONDecoder().decode(
                LVSRunSummaryReport.self,
                from: Data(contentsOf: summaryURL)
            )
        } catch {
            return [lvsDiagnostic(
                code: "LVS_SUMMARY_ARTIFACT_UNREADABLE",
                message: "The indexed LVS summary could not be decoded: \(error.localizedDescription)"
            )]
        }

        var diagnostics: [FlowDiagnostic] = []
        if summary.schemaVersion != LVSRunSummaryReport.currentSchemaVersion {
            diagnostics.append(lvsDiagnostic(
                code: "LVS_SUMMARY_SCHEMA_UNSUPPORTED",
                message: "LVS artifact coverage requires summary schemaVersion \(LVSRunSummaryReport.currentSchemaVersion); found \(summary.schemaVersion)."
            ))
        }
        let executionStatus = manifest.executionStatus
        let verdict = manifest.verdict
        let readiness = manifest.readiness
        let blockingReasons = manifest.blockingReasons
        if summary.summary.executionStatus != executionStatus
            || summary.summary.verdict != verdict
            || summary.summary.readiness != readiness
            || summary.summary.blockingReasons != blockingReasons {
            diagnostics.append(lvsDiagnostic(
                code: "LVS_SUMMARY_READINESS_LINEAGE_MISMATCH",
                message: "LVS summary execution contract does not match the engine manifest."
            ))
        }
        let reportOutput = manifest.outputs.first { $0.id == "report" && $0.kind == .report }
        if !url(summary.reportURL, matches: reportOutput, manifestURL: manifestURL, projectRoot: projectRoot) {
            diagnostics.append(lvsDiagnostic(
                code: "LVS_SUMMARY_REPORT_LINEAGE_MISMATCH",
                message: "LVS summary reportURL does not resolve to the manifest report output."
            ))
        }
        let manifestOutput = manifest.outputs.first { $0.id == "manifest" && $0.kind == .manifest }
        if !url(summary.manifestURL, matches: manifestOutput, manifestURL: manifestURL, projectRoot: projectRoot) {
            diagnostics.append(lvsDiagnostic(
                code: "LVS_SUMMARY_MANIFEST_LINEAGE_MISMATCH",
                message: "LVS summary manifestURL does not resolve to the manifest output."
            ))
        }

        let lineageArtifacts = requiredLVSLineageArtifacts(
            manifest: manifest,
            manifestURL: manifestURL,
            artifacts: artifacts,
            projectRoot: projectRoot
        ) + [summaryArtifact]
        let runScopes = Set(lineageArtifacts.compactMap { runScope(for: $0) })
        if lineageArtifacts.contains(where: { runScope(for: $0) == nil }) || runScopes.count != 1 {
            diagnostics.append(lvsDiagnostic(
                code: "LVS_ARTIFACT_RUN_LINEAGE_INVALID",
                message: "LVS summary, report, manifest, and correspondence must belong to one canonical run scope."
            ))
        }
        return diagnostics
    }

    private func lvsOptionalArtifactLineageDiagnostics(
        manifest: LVSArtifactManifest,
        manifestURL: URL,
        artifacts: [FlowArtifactBinding],
        projectRoot: URL
    ) -> [FlowDiagnostic] {
        let manifestOutputs = manifest.outputs.filter { output in
            isOptionalLVSArtifactIdentifier(output.id)
        }
        let flowArtifacts = artifacts.filter { artifact in
            artifact.kind == .netlist
                || isOptionalLVSArtifactIdentifier(artifact.artifactID)
        }
        let requiredArtifacts = requiredLVSLineageArtifacts(
            manifest: manifest,
            manifestURL: manifestURL,
            artifacts: artifacts,
            projectRoot: projectRoot
        )
        let summaryArtifacts = artifacts.filter { $0.artifactID == "lvs-summary" }
        let expectedRunScopes = Set((requiredArtifacts + summaryArtifacts).compactMap { runScope(for: $0) })
        let expectedRunScope = expectedRunScopes.count == 1 ? expectedRunScopes.first : nil
        var diagnostics: [FlowDiagnostic] = []
        for output in manifestOutputs {
            if (output.byteCount ?? 0) <= 0 {
                diagnostics.append(lvsDiagnostic(
                    code: "LVS_OPTIONAL_ARTIFACT_BYTE_COUNT_MISSING",
                    message: "Optional LVS output \(output.id) must retain a positive byte count."
                ))
            }
            if (output.sha256 ?? "").isEmpty {
                diagnostics.append(lvsDiagnostic(
                    code: "LVS_OPTIONAL_ARTIFACT_SHA256_MISSING",
                    message: "Optional LVS output \(output.id) must retain a SHA-256 digest."
                ))
            }
            if let artifact = indexedArtifact(
                for: output,
                manifestURL: manifestURL,
                artifacts: artifacts,
                projectRoot: projectRoot
            ) {
                diagnostics.append(contentsOf: optionalRunLineageDiagnostics(
                    artifact: artifact,
                    expectedRunScope: expectedRunScope
                ))
            }
        }
        for artifact in flowArtifacts {
            guard manifestOutputs.contains(where: { output in
                indexedArtifact(
                    for: output,
                    manifestURL: manifestURL,
                    artifacts: artifacts,
                    projectRoot: projectRoot
                )?.path == artifact.path
            }) else {
                diagnostics.append(lvsDiagnostic(
                    code: "LVS_OPTIONAL_ARTIFACT_MANIFEST_LINEAGE_MISSING",
                    message: "Indexed LVS artifact \(artifact.artifactID) is not retained by the engine manifest."
                ))
                continue
            }
        }
        return diagnostics
    }

    private func optionalRunLineageDiagnostics(
        artifact: FlowArtifactBinding,
        expectedRunScope: String?
    ) -> [FlowDiagnostic] {
        guard let artifactRunScope = runScope(for: artifact) else {
            return [lvsDiagnostic(
                code: "LVS_OPTIONAL_ARTIFACT_RUN_LINEAGE_MISSING",
                message: "Indexed LVS artifact \(artifact.artifactID) is outside a canonical run scope."
            )]
        }
        guard artifactRunScope == expectedRunScope else {
            return [lvsDiagnostic(
                code: "LVS_OPTIONAL_ARTIFACT_RUN_LINEAGE_MISMATCH",
                message: "Indexed LVS artifact \(artifact.artifactID) does not share the summary run scope."
            )]
        }
        return []
    }

    private func runScope(for artifact: FlowArtifactBinding) -> String? {
        let components = artifact.path.split(separator: "/")
        guard components.count >= 3,
              String(components[0]) == XcircuiteWorkspaceLayout.directoryName,
              components[1] == "runs" else {
            return nil
        }
        return components.prefix(3).joined(separator: "/")
    }

    private func isOptionalLVSArtifactIdentifier(_ identifier: String) -> Bool {
        let normalized = identifier.lowercased()
        return normalized.contains("extraction")
            || normalized.contains("extracted-layout")
            || normalized.contains("transform-ledger")
            || normalized.contains("transformation-ledger")
    }

    private func requiredLVSLineageArtifacts(
        manifest: LVSArtifactManifest,
        manifestURL: URL,
        artifacts: [FlowArtifactBinding],
        projectRoot: URL
    ) -> [FlowArtifactBinding] {
        ["report", "manifest", "lvs-correspondence"].compactMap { id in
            guard let output = manifest.outputs.first(where: { $0.id == id }) else {
                return nil
            }
            return indexedArtifact(
                for: output,
                manifestURL: manifestURL,
                artifacts: artifacts,
                projectRoot: projectRoot
            )
        }
    }

    private func indexedArtifact(
        for output: LVSArtifactRecord,
        manifestURL: URL,
        artifacts: [FlowArtifactBinding],
        projectRoot: URL
    ) -> FlowArtifactBinding? {
        let record = ManifestOutputRecord(
            id: output.id,
            kind: output.kind.rawValue,
            path: output.path,
            byteCount: output.byteCount.map(Int64.init),
            sha256: output.sha256
        )
        guard let path = projectRelativePath(
            for: record,
            manifestURL: manifestURL,
            projectRoot: projectRoot
        ) else {
            return nil
        }
        return artifacts.first { $0.path == path }
    }

    private func containedArtifactURL(
        for artifact: FlowArtifactBinding,
        projectRoot: URL
    ) -> URL? {
        let url = artifact.path.hasPrefix("/")
            ? URL(filePath: artifact.path)
            : projectRoot.appending(path: artifact.path)
        return pathBoundary.contains(url, projectRoot: projectRoot) ? url : nil
    }

    private func url(
        _ url: URL?,
        matches output: LVSArtifactRecord?,
        manifestURL: URL,
        projectRoot: URL
    ) -> Bool {
        guard let url, let output else { return false }
        let record = ManifestOutputRecord(
            id: output.id,
            kind: output.kind.rawValue,
            path: output.path,
            byteCount: output.byteCount.map(Int64.init),
            sha256: output.sha256
        )
        guard let expectedPath = projectRelativePath(
            for: record,
            manifestURL: manifestURL,
            projectRoot: projectRoot
        ) else {
            return false
        }
        return pathBoundary.relativePathIfContained(for: url, projectRoot: projectRoot) == expectedPath
    }

    private func lvsDiagnostic(code: String, message: String) -> FlowDiagnostic {
        FlowDiagnostic(severity: .error, code: code, message: message)
    }
}

private struct ManifestOutputRecord: Sendable, Hashable {
    var id: String
    var kind: String
    var path: String
    var byteCount: Int64?
    var sha256: String?
    var reference: ArtifactReference? = nil
    var producer: ProducerIdentity? = nil
}
