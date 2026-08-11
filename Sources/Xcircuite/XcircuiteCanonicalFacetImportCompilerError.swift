public enum XcircuiteCanonicalFacetImportCompilerError:
    Error,
    Sendable,
    Equatable
{
    case emptyInputSchemaID
    case zeroPageByteCount
    case zeroValidationReadCount
    case mutationInputSchemaReferenceMissing(
        artifactID: String,
        expectedSchemaID: String
    )
    case emptyPayload
    case payloadIdentityMismatch
}
