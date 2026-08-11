import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation

public struct XcircuiteArtifactBindingVerifier: Sendable {
    private let reader: any XcircuiteArtifactBindingReading
    private let digester: any ContentDigesting

    public init(
        reader: any XcircuiteArtifactBindingReading,
        digester: any ContentDigesting = SHA256ContentDigester()
    ) {
        self.reader = reader
        self.digester = digester
    }

    public func loadVerifiedContent(
        for binding: FlowArtifactBinding,
        maximumArtifactByteCount: UInt64
    ) async throws(XcircuiteArtifactBindingVerificationError) -> Data {
        guard maximumArtifactByteCount > 0 else {
            throw .zeroArtifactBudget
        }
        let reference = binding.reference
        guard reference.byteCount <= maximumArtifactByteCount else {
            throw .artifactBudgetExceeded(
                actual: reference.byteCount,
                maximum: maximumArtifactByteCount
            )
        }
        let data: Data
        do {
            data = try await reader.loadArtifactContent(for: binding)
        } catch {
            throw .artifactReadFailed(String(describing: error))
        }
        guard UInt64(data.count) == reference.byteCount else {
            throw .artifactSizeMismatch(
                expected: reference.byteCount,
                actual: UInt64(data.count)
            )
        }
        let actualDigest: ContentDigest
        do {
            actualDigest = try digester.digest(data: data)
        } catch {
            throw .artifactDigestComputationFailed(String(describing: error))
        }
        guard actualDigest == reference.digest else {
            throw .artifactDigestMismatch(
                expected: reference.digest,
                actual: actualDigest
            )
        }
        return data
    }
}
