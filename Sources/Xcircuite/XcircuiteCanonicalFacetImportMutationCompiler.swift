import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore

public struct XcircuiteCanonicalFacetImportMutationCompiler:
    XcircuiteMutationPlanCompiling,
    Sendable
{
    private let schemaID: DesignSchemaID
    private let schemaVersion: SchemaVersion
    private let adapterVersion: String
    private let targetFacet: DesignFacetID
    private let segmentID: DesignMutationPlanSegmentID
    private let pageByteCount: UInt64
    private let validationReadCount: UInt64
    private let verifiedInputReader: XcircuiteVerifiedMutationInputReader

    public init(
        inputSchemaID: String,
        schemaID: DesignSchemaID,
        schemaVersion: SchemaVersion,
        adapterVersion: String,
        targetFacet: DesignFacetID,
        segmentID: DesignMutationPlanSegmentID,
        pageByteCount: UInt64,
        validationReadCount: UInt64,
        inputReader: any XcircuiteMutationInputReading
    ) throws(XcircuiteCanonicalFacetImportCompilerError) {
        guard !inputSchemaID.isEmpty else { throw .emptyInputSchemaID }
        guard pageByteCount > 0 else { throw .zeroPageByteCount }
        guard validationReadCount > 0 else { throw .zeroValidationReadCount }
        self.schemaID = schemaID
        self.schemaVersion = schemaVersion
        self.adapterVersion = adapterVersion
        self.targetFacet = targetFacet
        self.segmentID = segmentID
        self.pageByteCount = pageByteCount
        self.validationReadCount = validationReadCount
        verifiedInputReader = XcircuiteVerifiedMutationInputReader(
            inputSchemaID: inputSchemaID,
            inputReader: inputReader
        )
    }

    public func compileMutationPlan(
        _ request: XcircuiteMutationPlanCompilationRequest,
        baseSnapshot _: DesignReadSnapshotView
    ) async throws -> DesignMutationPlan {
        let input = request.mutationInputArtifact
        let payload = try await verifiedInputReader.read(for: request)
        let payloadDigest = try DesignMutationPlanDigest.payload(
            payload,
            using: SHA256ContentDigester()
        )
        let payloadByteCount = UInt64(payload.count)
        let expectedWriteCount = ((payloadByteCount - 1) / pageByteCount) + 1
        let segment = try DesignMutationPlanSegment(
            id: segmentID,
            schemaID: schemaID,
            schemaVersion: schemaVersion,
            adapterVersion: adapterVersion,
            targetFacet: targetFacet,
            payload: payload,
            payloadDigest: payloadDigest,
            expectedWriteCount: expectedWriteCount
        )
        let boundedValidationReadCount = min(
            validationReadCount,
            request.editScope.budget.maximumValidationWorkUnitCount
        )
        let budget = try DesignMutationPlanBudget(
            maximumSegmentCount: 1,
            maximumPayloadByteCount: payloadByteCount,
            maximumPreparedWriteCount: expectedWriteCount,
            maximumValidationReadCount: boundedValidationReadCount
        )
        let scope = request.editScope
        let planDigest = try DesignMutationPlanDigest.plan(
            databaseID: scope.databaseID,
            baseRevision: scope.baseRevision,
            designSchemaBundleDigest: request.designSchemaBundleDigest,
            dependencyRootDigest: scope.dependencyRootDigest,
            semanticDependencyGraphDigest: scope.semanticGraphDigest,
            sourceEvidenceDigest: input.reference.digest,
            budget: budget,
            segments: [segment],
            using: SHA256ContentDigester()
        )
        return DesignMutationPlan(
            databaseID: scope.databaseID,
            baseRevision: scope.baseRevision,
            designSchemaBundleDigest: request.designSchemaBundleDigest,
            dependencyRootDigest: scope.dependencyRootDigest,
            semanticDependencyGraphDigest: scope.semanticGraphDigest,
            sourceEvidenceDigest: input.reference.digest,
            budget: budget,
            segments: [segment],
            planDigest: planDigest
        )
    }
}
