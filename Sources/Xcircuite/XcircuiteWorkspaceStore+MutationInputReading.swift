import DesignFlowKernel
import Foundation

extension XcircuiteWorkspaceStore: XcircuiteMutationInputReading {
    public func readMutationInput(
        _ binding: FlowArtifactBinding,
        maximumByteCount: UInt64
    ) async throws -> [UInt8] {
        let declaredByteCount = binding.reference.byteCount
        guard declaredByteCount <= maximumByteCount else {
            throw XcircuiteMutationInputReadError.payloadBudgetExceeded(
                actual: declaredByteCount,
                maximum: maximumByteCount
            )
        }
        let data = try await loadArtifactContent(for: binding)
        guard UInt64(data.count) == declaredByteCount else {
            throw XcircuiteMutationInputReadError.payloadIdentityMismatch
        }

        // DesignMutationPlan currently owns its segment payload. This copy is the
        // explicit persistence boundary between the bounded artifact read and plan ownership.
        return Array(data)
    }
}
