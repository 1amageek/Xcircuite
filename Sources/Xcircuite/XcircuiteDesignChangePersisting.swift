import DesignFlowKernel

/// Admits design changes and retains them as immutable artifacts.
public protocol XcircuiteDesignChangePersisting: Sendable {
    /// Admits `change` and retains its canonical encoding.
    func persist(
        _ change: XcircuiteDesignChange
    ) async throws -> FlowArtifactBinding
}
