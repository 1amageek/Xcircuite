public protocol XcircuiteDependencyRetentionVerifying: Sendable {
    func verify(
        _ request: XcircuiteDependencyRetentionVerificationRequest
    ) async throws -> XcircuiteDependencyRetentionVerificationReceipt
}
