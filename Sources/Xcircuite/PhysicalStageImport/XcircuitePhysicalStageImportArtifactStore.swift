import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation
import PhysicalDesignCore

/// Read-only exporter sources with aggregate reservation before suspension.
actor XcircuitePhysicalStageImportArtifactStore: PhysicalDesignArtifactStore {
    private let reader: any XcircuiteMutationInputReading
    private let declared: Set<PhysicalDesignArtifactBinding>
    private var remainingBytes: UInt64
    private var retained: [PhysicalDesignArtifactBinding: Data] = [:]

    init(reader: any XcircuiteMutationInputReading,
         declared: [PhysicalDesignArtifactBinding], maximumByteCount: UInt64) {
        self.reader = reader; self.declared = Set(declared); remainingBytes = maximumByteCount
    }

    func read(_ binding: PhysicalDesignArtifactBinding) async throws -> Data {
        guard declared.contains(binding) else {
            throw XcircuitePhysicalStageImportError.undeclaredSourceArtifact(binding.reference)
        }
        if let cached = retained[binding] { return cached }
        guard binding.reference.byteCount <= remainingBytes else {
            throw XcircuitePhysicalStageImportError.sourceBudgetExceeded
        }
        remainingBytes -= binding.reference.byteCount
        let bytes = try await reader.readMutationInput(
            readBinding(for: binding), maximumByteCount: binding.reference.byteCount)
        guard UInt64(bytes.count) == binding.reference.byteCount else {
            throw XcircuiteStageImportPlanningError.artifactIdentityMismatch(logicalID: binding.logicalID)
        }
        let value = Data(bytes)
        retained[binding] = value
        return value
    }

    private func readBinding(for binding: PhysicalDesignArtifactBinding) throws -> FlowArtifactBinding {
        // The domain permits path logical IDs. This token belongs only to the read
        // adapter; preserve the original reference, descriptor and source location.
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let identity = try SHA256ContentDigester().digest(data: encoder.encode(binding.reference), using: .sha256)
        let availability: ArtifactAvailability
        switch binding.availability {
        case .local(let id, _, let path):
            availability = .local(artifactID: id, rootID: XcircuiteWorkspaceStore.workspaceArtifactRootID, relativePath: path)
        case .service: availability = binding.availability
        }
        return try FlowArtifactBinding(logicalID: "physical-import-source-" + identity.hexadecimalValue,
            reference: binding.reference, availability: availability)
    }

    func write(_ artifacts: [PhysicalDesignArtifactWrite]) async throws -> [PhysicalDesignArtifactBinding] {
        throw XcircuitePhysicalStageImportError.readOnlyArtifactStore
    }
}
