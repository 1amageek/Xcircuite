import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation

struct XcircuiteStageImportPlanningSupport: Sendable {
    let inputReader: any XcircuiteMutationInputReading

    func loadContext<Value: Decodable>(
        _ type: Value.Type,
        inputSchemaID: String,
        request: XcircuiteMutationPlanCompilationRequest
    ) async throws(XcircuiteStageImportPlanningError) -> (value: Value, byteCount: UInt64) {
        let binding = request.mutationInputArtifact
        let artifactID = binding.reference.id.description
        guard request.sourceReferences.contains(where: {
            $0.artifactID == artifactID && $0.kind == inputSchemaID
        }) else {
            throw .contextSchemaReferenceMissing(
                artifactID: artifactID,
                schemaID: inputSchemaID
            )
        }
        let bytes = try await loadVerified(
            binding,
            maximumByteCount: request.editScope.budget.maximumPayloadByteCount
        )
        do {
            return (
                try JSONDecoder().decode(type, from: Data(bytes)),
                UInt64(bytes.count)
            )
        } catch {
            throw .artifactDecodeFailed(
                logicalID: binding.logicalID,
                reason: String(describing: error)
            )
        }
    }

    func requiredArtifact(
        logicalID: String,
        in stageResult: FlowStageResult
    ) throws(XcircuiteStageImportPlanningError) -> FlowArtifactBinding {
        let matches = stageResult.artifacts.filter { $0.logicalID == logicalID }
        guard let binding = matches.first else {
            throw .artifactMissing(logicalID: logicalID)
        }
        guard matches.count == 1 else {
            throw .duplicateArtifact(logicalID: logicalID)
        }
        return binding
    }

    func loadVerified(
        _ binding: FlowArtifactBinding,
        maximumByteCount: UInt64
    ) async throws(XcircuiteStageImportPlanningError) -> [UInt8] {
        guard binding.reference.byteCount <= maximumByteCount else {
            throw .artifactBudgetExceeded(
                actual: binding.reference.byteCount,
                maximum: maximumByteCount
            )
        }
        let bytes: [UInt8]
        do {
            bytes = try await inputReader.readMutationInput(
                binding,
                maximumByteCount: maximumByteCount
            )
        } catch {
            throw .artifactReadFailed(
                logicalID: binding.logicalID,
                reason: String(describing: error)
            )
        }
        guard UInt64(bytes.count) == binding.reference.byteCount else {
            throw .artifactIdentityMismatch(logicalID: binding.logicalID)
        }
        let digest: ContentDigest
        do {
            digest = try DesignMutationPlanDigest.payload(
                bytes,
                using: SHA256ContentDigester()
            )
        } catch {
            throw .artifactReadFailed(
                logicalID: binding.logicalID,
                reason: String(describing: error)
            )
        }
        guard digest == binding.reference.digest else {
            throw .artifactIdentityMismatch(logicalID: binding.logicalID)
        }
        return bytes
    }

    func remainingByteCount(
        maximum: UInt64,
        consumed: UInt64
    ) throws(XcircuiteStageImportPlanningError) -> UInt64 {
        guard consumed < maximum else {
            throw .artifactBudgetExceeded(actual: consumed, maximum: maximum)
        }
        return maximum - consumed
    }

    func requireFacetRoot(
        _ facetID: DesignFacetID,
        expectedRoot: ContentDigest,
        snapshot: DesignReadSnapshotView
    ) throws(XcircuiteStageImportPlanningError) {
        guard let actualRoot = snapshot.facetRoots.first(where: {
            $0.facetID == facetID
        })?.digest else {
            throw .facetRootMissing(facetID)
        }
        guard actualRoot == expectedRoot else {
            throw .facetRootMismatch(
                facetID: facetID,
                expected: expectedRoot,
                actual: actualRoot
            )
        }
    }

    func sourceEvidenceDigest(
        for stageResult: FlowStageResult
    ) throws(XcircuiteStageImportPlanningError) -> ContentDigest {
        do {
            return try XcircuiteStageImportEvidenceDigest.digest(
                for: stageResult
            )
        } catch {
            throw .sourceEvidenceDigestFailed(reason: String(describing: error))
        }
    }
}
