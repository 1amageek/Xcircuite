import CircuiteFoundationCrypto
import DesignDatabaseCore

struct XcircuiteVerifiedMutationInputReader: Sendable {
    let inputSchemaID: String
    let inputReader: any XcircuiteMutationInputReading

    func read(
        for request: XcircuiteMutationPlanCompilationRequest
    ) async throws -> [UInt8] {
        let input = request.mutationInputArtifact
        let inputArtifactID = input.reference.id.description
        guard request.sourceReferences.contains(where: {
            $0.artifactID == inputArtifactID && $0.kind == inputSchemaID
        }) else {
            throw XcircuiteCanonicalFacetImportCompilerError
                .mutationInputSchemaReferenceMissing(
                    artifactID: inputArtifactID,
                    expectedSchemaID: inputSchemaID
                )
        }
        let payload = try await inputReader.readMutationInput(
            input,
            maximumByteCount: request.editScope.budget.maximumPayloadByteCount
        )
        guard !payload.isEmpty else {
            throw XcircuiteCanonicalFacetImportCompilerError.emptyPayload
        }
        guard let payloadByteCount = UInt64(exactly: payload.count),
              payloadByteCount == input.reference.byteCount else {
            throw XcircuiteCanonicalFacetImportCompilerError
                .payloadIdentityMismatch
        }
        let payloadDigest = try DesignMutationPlanDigest.payload(
            payload,
            using: SHA256ContentDigester()
        )
        guard payloadDigest == input.reference.digest else {
            throw XcircuiteCanonicalFacetImportCompilerError
                .payloadIdentityMismatch
        }
        return payload
    }
}
