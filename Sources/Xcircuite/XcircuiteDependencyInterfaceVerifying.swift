public protocol XcircuiteDependencyInterfaceVerifying: Sendable {
    func verify(
        _ request: XcircuiteDependencyInterfaceVerificationRequest
    ) async throws -> XcircuiteDependencyInterfaceVerificationReceipt
}
