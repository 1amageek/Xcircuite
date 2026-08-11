import DesignFlowKernel
import Foundation

public struct XcircuiteCandidateVerificationContextArtifactLoader: Sendable {
    private let reader: any XcircuiteArtifactBindingReading

    public init(reader: any XcircuiteArtifactBindingReading) {
        self.reader = reader
    }

    public func load(
        _ binding: FlowArtifactBinding
    ) async throws(XcircuiteCandidateVerificationContextArtifactError)
        -> XcircuiteCandidateVerificationContext {
        let data: Data
        do {
            data = try await XcircuiteArtifactBindingVerifier(
                reader: reader
            ).loadVerifiedContent(
                for: binding,
                maximumArtifactByteCount: XcircuiteCandidateVerificationContext
                    .maximumEncodedByteCount
            )
        } catch let error {
            throw .artifactVerificationFailed(error)
        }
        let context: XcircuiteCandidateVerificationContext
        do {
            context = try JSONDecoder().decode(
                XcircuiteCandidateVerificationContext.self,
                from: data
            )
        } catch {
            throw .decodeFailed(String(describing: error))
        }
        let expectedLogicalID: String
        do {
            expectedLogicalID = try XcircuiteCandidateVerificationContext
                .logicalID(for: context.stageID)
        } catch {
            throw .logicalIDDerivationFailed(String(describing: error))
        }
        guard binding.logicalID == expectedLogicalID else {
            throw .logicalIDMismatch(
                expected: expectedLogicalID,
                actual: binding.logicalID
            )
        }
        do {
            try XcircuiteCandidateVerificationContextValidator().validate(context)
        } catch let error {
            throw .invalidContext(error)
        }
        return context
    }
}
