import CircuiteFoundation
import DFTCore
import DFTDesignDatabaseSchema
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import LogicDesignDatabaseSchema
import StandardCellLibraryDesignDatabaseSchema
import TimingDesignDatabaseSchema

public struct XcircuiteDFTDesignImportPlanner:
    XcircuiteDesignImportPlanning,
    Sendable
{
    public static let inputSchemaID = "stage-import.dft.v1"

    private let support: XcircuiteStageImportPlanningSupport
    private let domainPlanner: any DFTDesignImportPlanning

    public init(
        inputReader: any XcircuiteMutationInputReading,
        domainPlanner: any DFTDesignImportPlanning = DFTDatabaseImportPlanner()
    ) {
        support = XcircuiteStageImportPlanningSupport(inputReader: inputReader)
        self.domainPlanner = domainPlanner
    }

    public func compileImportMutationPlan(
        stageResult: FlowStageResult,
        request: XcircuiteMutationPlanCompilationRequest,
        baseSnapshot: DesignReadSnapshotView
    ) async throws -> DesignMutationPlan {
        let loaded = try await support.loadContext(
            XcircuiteDFTStageImportContext.self,
            inputSchemaID: Self.inputSchemaID,
            request: request
        )
        let context = loaded.value
        guard context.schemaVersion == XcircuiteDFTStageImportContext.currentSchemaVersion else {
            throw XcircuiteStageImportPlanningError.invalidContextSchemaVersion(
                expected: XcircuiteDFTStageImportContext.currentSchemaVersion,
                actual: context.schemaVersion
            )
        }
        guard !context.sourceArtifactLogicalID.isEmpty,
              !context.resultLogicalID.isEmpty else {
            throw XcircuiteStageImportPlanningError.invalidContextField(
                "DFT artifact logical IDs"
            )
        }
        let sourceBinding = try support.requiredArtifact(
            logicalID: context.sourceArtifactLogicalID,
            in: stageResult
        )
        guard sourceBinding.role == .input,
              sourceBinding.kind == .constraints,
              sourceBinding.format == .json else {
            throw XcircuiteStageImportPlanningError.artifactDescriptorMismatch(
                logicalID: sourceBinding.logicalID
            )
        }
        let resultBinding = try support.requiredArtifact(
            logicalID: context.resultLogicalID,
            in: stageResult
        )
        guard resultBinding.role == .output,
              resultBinding.kind == .report,
              resultBinding.format == .json else {
            throw XcircuiteStageImportPlanningError.artifactDescriptorMismatch(
                logicalID: resultBinding.logicalID
            )
        }
        var consumed = loaded.byteCount
        _ = try await support.loadVerified(
            sourceBinding,
            maximumByteCount: support.remainingByteCount(
                maximum: request.editScope.budget.maximumPayloadByteCount,
                consumed: consumed
            )
        )
        consumed += sourceBinding.reference.byteCount
        let resultBytes = try await support.loadVerified(
            resultBinding,
            maximumByteCount: support.remainingByteCount(
                maximum: request.editScope.budget.maximumPayloadByteCount,
                consumed: consumed
            )
        )
        let result: DFTResult
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            result = try decoder.decode(DFTResult.self, from: Data(resultBytes))
        } catch {
            throw XcircuiteStageImportPlanningError.artifactDecodeFailed(
                logicalID: resultBinding.logicalID,
                reason: String(describing: error)
            )
        }
        try requireExactSourceRoots(context, snapshot: baseSnapshot)
        do {
            return try domainPlanner.compileImport(
                DFTDatabaseImportRequest(
                    sourceLogic: context.sourceLogic,
                    sourceLibrary: context.sourceLibrary,
                    sourceTiming: context.sourceTiming,
                    sourceArtifact: sourceBinding.reference,
                    result: result,
                    atpgConfiguration: context.atpgConfiguration,
                    metadata: context.metadata,
                    segmentID: try DesignMutationPlanSegmentID(
                        rawValue: "stage-import-dft-design"
                    ),
                    databaseID: request.editScope.databaseID,
                    baseRevision: request.editScope.baseRevision,
                    designSchemaBundleDigest: request.designSchemaBundleDigest,
                    dependencyRootDigest: request.editScope.dependencyRootDigest,
                    semanticDependencyGraphDigest: request.editScope.semanticGraphDigest,
                    sourceEvidenceDigest: try support.sourceEvidenceDigest(for: stageResult)
                )
            )
        } catch {
            throw XcircuiteStageImportPlanningError.domainImportFailed(
                reason: String(describing: error)
            )
        }
    }

    private func requireExactSourceRoots(
        _ context: XcircuiteDFTStageImportContext,
        snapshot: DesignReadSnapshotView
    ) throws {
        try support.requireFacetRoot(
            context.sourceLogic.sourceFacet.designFacetID,
            expectedRoot: context.sourceLogic.sourceRootDigest,
            snapshot: snapshot
        )
        try support.requireFacetRoot(
            context.sourceLibrary.sourceFacet.designFacetID,
            expectedRoot: context.sourceLibrary.sourceRootDigest,
            snapshot: snapshot
        )
        if let sourceTiming = context.sourceTiming {
            try support.requireFacetRoot(
                sourceTiming.sourceFacet.designFacetID,
                expectedRoot: sourceTiming.sourceRootDigest,
                snapshot: snapshot
            )
        }
    }
}
