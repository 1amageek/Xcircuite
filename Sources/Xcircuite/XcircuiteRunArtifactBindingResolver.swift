import CircuiteFoundation
import DesignFlowKernel
import Foundation

struct XcircuiteRunArtifactBindingResolver: Sendable {
    private static let maximumRetainedStageResultByteCount: UInt64 = 16 * 1_024 * 1_024

    func resolve(
        references: [ArtifactReference],
        runID: String,
        infrastructure: any FlowRunInfrastructure,
        additionalAvailableArtifacts: [FlowArtifactBinding] = []
    ) async throws -> [FlowArtifactBinding] {
        let ledger = try await infrastructure.loadRunLedger(runID: runID)
        guard ledger.runID == runID,
              ledger.runManifest.runID == runID else {
            throw XcircuiteRunArtifactBindingResolutionError
                .ledgerIdentityMismatch(
                    expected: runID,
                    ledger: ledger.runID,
                    manifest: ledger.runManifest.runID
                )
        }
        let plannedInputs = ledger.plan?.stageInputs.flatMap(\.artifacts) ?? []
        let retainedStageArtifacts = try await retainedStageArtifacts(
            in: ledger,
            runID: runID,
            infrastructure: infrastructure
        )
        let available = Set(
            ledger.runManifest.artifacts
                + ledger.artifacts
                + plannedInputs
                + ledger.stages.flatMap(\.artifacts)
                + retainedStageArtifacts
        )
        var resolved: [FlowArtifactBinding] = []
        resolved.reserveCapacity(references.count)
        for reference in references {
            let retained = FlowArtifactBinding.distinctAvailabilityBindings(for: reference, in: available)
            let matches = retained.isEmpty
                ? FlowArtifactBinding.distinctAvailabilityBindings(for: reference, in: additionalAvailableArtifacts)
                : retained
            guard matches.count == 1, let binding = matches.first else {
                throw XcircuiteRunArtifactBindingResolutionError
                    .availabilityBindingCount(
                        artifactID: reference.id,
                        count: matches.count
                    )
            }
            let integrity = await infrastructure.verifyArtifact(binding)
            guard integrity.isVerified else {
                throw XcircuiteRunArtifactBindingResolutionError.integrityFailed(
                    artifactID: reference.id,
                    issueCodes: integrity.issues.map(\.code.rawValue).sorted()
                )
            }
            resolved.append(binding)
        }
        return resolved
    }

    private func retainedStageArtifacts(
        in ledger: FlowRunLedger,
        runID: String,
        infrastructure: any FlowRunInfrastructure
    ) async throws -> [FlowArtifactBinding] {
        let prefix = ".xcircuite/runs/\(runID)/stages/"
        let suffix = "/result.json"
        let resultBindings = ledger.artifacts.filter { binding in
            binding.role == .output
                && binding.kind == .other
                && binding.format == .json
                && binding.path.hasPrefix(prefix)
                && binding.path.hasSuffix(suffix)
        }
        var stageIDs = Set<String>()
        var artifacts: [FlowArtifactBinding] = []
        for binding in resultBindings {
            let stageID = String(
                binding.path
                    .dropFirst(prefix.count)
                    .dropLast(suffix.count)
            )
            guard !stageID.isEmpty,
                  stageIDs.insert(stageID).inserted else {
                throw XcircuiteRunArtifactBindingResolutionError
                    .retainedStageResultCount(
                        stageID: stageID,
                        count: resultBindings.filter {
                            $0.path == "\(prefix)\(stageID)\(suffix)"
                        }.count
                    )
            }
            let expectedLogicalID = "\(stageID)-result"
            guard binding.logicalID == expectedLogicalID else {
                throw XcircuiteRunArtifactBindingResolutionError
                    .retainedStageResultIdentityMismatch(
                        expected: expectedLogicalID,
                        actual: binding.logicalID
                    )
            }
            guard binding.reference.byteCount
                    <= Self.maximumRetainedStageResultByteCount else {
                throw XcircuiteRunArtifactBindingResolutionError
                    .retainedStageResultTooLarge(
                        logicalID: binding.logicalID,
                        actual: binding.reference.byteCount,
                        maximum: Self.maximumRetainedStageResultByteCount
                    )
            }
            let integrity = await infrastructure.verifyArtifact(binding)
            guard integrity.isVerified else {
                throw XcircuiteRunArtifactBindingResolutionError
                    .retainedStageResultIntegrityFailed(
                        logicalID: binding.logicalID,
                        issueCodes: integrity.issues.map(\.code.rawValue).sorted()
                    )
            }
            let result: FlowStageResult
            do {
                result = try JSONDecoder().decode(
                    FlowStageResult.self,
                    from: await infrastructure.loadArtifactContent(for: binding)
                )
            } catch {
                throw XcircuiteRunArtifactBindingResolutionError
                    .retainedStageResultDecodeFailed(
                        logicalID: binding.logicalID,
                        reason: String(describing: error)
                    )
            }
            guard result.stageID == stageID else {
                throw XcircuiteRunArtifactBindingResolutionError
                    .retainedStageResultIdentityMismatch(
                        expected: stageID,
                        actual: result.stageID
                    )
            }
            if result.status == .succeeded {
                artifacts.append(contentsOf: result.artifacts)
            }
        }
        return artifacts
    }
}
