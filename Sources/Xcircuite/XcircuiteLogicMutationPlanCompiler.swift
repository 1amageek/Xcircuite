import CircuiteFoundation
import DesignDatabaseCore
import Foundation
import LogicDesignDatabaseSchema

public struct XcircuiteLogicMutationPlanCompiler:
    XcircuiteMutationPlanCompiling,
    Sendable
{
    private let facet: LogicDatabaseFacet
    private let segmentID: DesignMutationPlanSegmentID
    private let verifiedInputReader: XcircuiteVerifiedMutationInputReader

    public init(
        context: XcircuiteMutationPlanCompilerFactoryContext
    ) throws(XcircuiteLogicMutationPlanCompilerError) {
        let expectedSchemaID: DesignSchemaID
        do {
            expectedSchemaID = try LogicDesignDatabaseSchema.schemaID
        } catch {
            throw .schemaMismatch(
                expected: "lsi.logic-design",
                actual: context.schemaID.rawValue
            )
        }
        guard context.schemaID == expectedSchemaID else {
            throw .schemaMismatch(
                expected: expectedSchemaID.rawValue,
                actual: context.schemaID.rawValue
            )
        }
        guard context.adapterVersion == LogicDesignDatabaseSchema.adapterVersion else {
            throw .adapterVersionMismatch(
                expected: LogicDesignDatabaseSchema.adapterVersion,
                actual: context.adapterVersion
            )
        }
        guard let facet = LogicDatabaseFacet(
            rawValue: context.targetFacet.rawValue
        ) else {
            throw .unsupportedFacet(context.targetFacet.rawValue)
        }
        self.facet = facet
        segmentID = context.segmentID
        verifiedInputReader = XcircuiteVerifiedMutationInputReader(
            inputSchemaID: context.inputSchemaID,
            inputReader: context.inputReader
        )
    }

    public func compileMutationPlan(
        _ request: XcircuiteMutationPlanCompilationRequest,
        baseSnapshot: DesignReadSnapshotView
    ) async throws -> DesignMutationPlan {
        try validateExactScope(request, baseSnapshot: baseSnapshot)
        let payload = try await verifiedInputReader.read(for: request)
        let importValue = try LogicDatabaseCanonicalCodec.decode(
            Data(payload),
            facet: facet
        )
        return try await LogicDatabaseMutationPlanCompiler().compile(
            importValue,
            segmentID: segmentID,
            baseSnapshot: baseSnapshot,
            sourceEvidenceDigest: request.mutationInputArtifact.reference.digest
        )
    }

    private func validateExactScope(
        _ request: XcircuiteMutationPlanCompilationRequest,
        baseSnapshot: DesignReadSnapshotView
    ) throws(XcircuiteLogicMutationPlanCompilerError) {
        guard request.editScope.baseRevision == baseSnapshot.revision else {
            throw .baseSnapshotScopeMismatch(field: "baseRevision")
        }
        guard request.designSchemaBundleDigest
            == baseSnapshot.designSchemaBundleDigest else {
            throw .baseSnapshotScopeMismatch(field: "designSchemaBundleDigest")
        }
        guard request.editScope.dependencyRootDigest
            == baseSnapshot.dependencyRootDigest else {
            throw .baseSnapshotScopeMismatch(field: "dependencyRootDigest")
        }
        guard request.editScope.semanticGraphDigest
            == baseSnapshot.semanticDependencyGraphDigest else {
            throw .baseSnapshotScopeMismatch(field: "semanticGraphDigest")
        }
    }
}
