import CircuiteFoundation
import DesignFlowKernel
import Foundation

struct XcircuiteCandidateVerificationInputResolver: Sendable {
    func resolveForExecution(
        declarations: [XcircuiteCandidateVerificationInputDeclaration],
        availableArtifacts: [FlowArtifactBinding],
        maximumArtifactByteCount: UInt64,
        context: FlowExecutionContext
    ) async throws(XcircuiteCandidateVerificationInputResolutionError)
        -> [FlowArtifactBinding] {
        var resolved: [FlowArtifactBinding] = []
        resolved.reserveCapacity(declarations.count)
        let projectRoot: URL
        let runDirectory: URL
        do {
            projectRoot = try context.xcircuiteProjectRoot()
            runDirectory = try context.xcircuiteRunDirectory()
        } catch {
            throw .executionContextInvalid(String(describing: error))
        }
        for declaration in declarations {
            let binding: FlowArtifactBinding
            switch declaration {
            case .artifact(let reference):
                let matches = availableArtifacts.filter {
                    $0.reference == reference
                }
                guard matches.count == 1, let match = matches.first else {
                    throw .staticArtifactCount(
                        artifactID: reference.id,
                        count: matches.count
                    )
                }
                binding = match
            case .stageArtifact(let selector):
                do {
                    binding = try await XcircuiteFlowInputReference
                        .stageArtifact(selector)
                        .resolveStageArtifactReference(
                            selector,
                            projectRoot: projectRoot,
                            runDirectory: runDirectory,
                            infrastructure: context.infrastructure
                        )
                } catch {
                    throw .executionContextInvalid(String(describing: error))
                }
            }
            let integrity = await context.infrastructure.verifyArtifact(binding)
            guard integrity.isVerified else {
                throw .artifactIntegrityFailed(
                    artifactID: binding.reference.id,
                    issues: integrity.issues.map { $0.code.rawValue }
                )
            }
            resolved.append(binding)
        }
        try validateResolved(
            resolved,
            maximumArtifactByteCount: maximumArtifactByteCount
        )
        return resolved
    }

    func resolveAfterRun(
        declarations: [XcircuiteCandidateVerificationInputDeclaration],
        availableArtifacts: [FlowArtifactBinding],
        stageResults: [String: FlowStageResult],
        reader: any XcircuiteArtifactBindingReading,
        maximumArtifactByteCount: UInt64
    ) async throws(XcircuiteCandidateVerificationInputResolutionError)
        -> [FlowArtifactBinding] {
        var resolved: [FlowArtifactBinding] = []
        resolved.reserveCapacity(declarations.count)
        for declaration in declarations {
            let binding: FlowArtifactBinding
            switch declaration {
            case .artifact(let reference):
                let matches = availableArtifacts.filter {
                    $0.reference == reference
                }
                guard matches.count == 1, let match = matches.first else {
                    throw .staticArtifactCount(
                        artifactID: reference.id,
                        count: matches.count
                    )
                }
                binding = match
            case .stageArtifact(let selector):
                guard let stageResult = stageResults[selector.stageID] else {
                    throw .stageResultMissing(selector.stageID)
                }
                guard stageResult.status == .succeeded else {
                    throw .stageResultDidNotSucceed(
                        stageID: selector.stageID,
                        status: stageResult.status
                    )
                }
                do {
                    binding = try XcircuiteStageArtifactBindingSelector()
                        .select(selector, from: stageResult.artifacts)
                } catch let error {
                    throw .stageArtifactSelectionFailed(error)
                }
            }
            do {
                _ = try await XcircuiteArtifactBindingVerifier(reader: reader)
                    .loadVerifiedContent(
                        for: binding,
                        maximumArtifactByteCount: maximumArtifactByteCount
                    )
            } catch let error {
                throw .artifactVerificationFailed(
                    artifactID: binding.reference.id,
                    error: error
                )
            }
            resolved.append(binding)
        }
        try validateResolved(
            resolved,
            maximumArtifactByteCount: maximumArtifactByteCount
        )
        return resolved
    }

    private func validateResolved(
        _ artifacts: [FlowArtifactBinding],
        maximumArtifactByteCount: UInt64
    ) throws(XcircuiteCandidateVerificationInputResolutionError) {
        var artifactIDs = Set<ArtifactID>()
        var totalByteCount: UInt64 = 0
        for artifact in artifacts {
            guard artifactIDs.insert(artifact.reference.id).inserted else {
                throw .duplicateResolvedArtifact(artifact.reference.id)
            }
            let addition = totalByteCount.addingReportingOverflow(
                artifact.reference.byteCount
            )
            guard !addition.overflow else {
                throw .artifactBudgetOverflow
            }
            totalByteCount = addition.partialValue
        }
        guard totalByteCount <= maximumArtifactByteCount else {
            throw .artifactBudgetExceeded(
                actual: totalByteCount,
                maximum: maximumArtifactByteCount
            )
        }
    }
}
