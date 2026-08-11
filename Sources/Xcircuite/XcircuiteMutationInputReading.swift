import DesignFlowKernel

public protocol XcircuiteMutationInputReading: Sendable {
    func readMutationInput(
        _ binding: FlowArtifactBinding,
        maximumByteCount: UInt64
    ) async throws -> [UInt8]
}
