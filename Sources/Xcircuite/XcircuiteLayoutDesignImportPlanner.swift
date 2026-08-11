import CircuiteFoundation
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import LayoutCore
import LayoutDesignDatabaseSchema
import LayoutIO
import PDKDesignDatabaseSchema

public struct XcircuiteLayoutDesignImportPlanner:
    XcircuiteDesignImportPlanning,
    Sendable
{
    public static let inputSchemaID = "stage-import.layout.v1"

    private let support: XcircuiteStageImportPlanningSupport
    private let domainPlanner: any LayoutDesignImportPlanning

    public init(
        inputReader: any XcircuiteMutationInputReading,
        domainPlanner: any LayoutDesignImportPlanning = LayoutDatabaseImportPlanner()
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
            XcircuiteLayoutStageImportContext.self,
            inputSchemaID: Self.inputSchemaID,
            request: request
        )
        let context = loaded.value
        guard context.schemaVersion == XcircuiteLayoutStageImportContext.currentSchemaVersion else {
            throw XcircuiteStageImportPlanningError.invalidContextSchemaVersion(
                expected: XcircuiteLayoutStageImportContext.currentSchemaVersion,
                actual: context.schemaVersion
            )
        }
        guard !context.documentLogicalID.isEmpty,
              !context.sourceArtifactLogicalID.isEmpty else {
            throw XcircuiteStageImportPlanningError.invalidContextField(
                "layout artifact logical IDs"
            )
        }
        let documentBinding = try support.requiredArtifact(
            logicalID: context.documentLogicalID,
            in: stageResult
        )
        guard documentBinding.role.rawValue == "output-layout-document",
              documentBinding.kind == .layout,
              documentBinding.format == .json else {
            throw XcircuiteStageImportPlanningError.artifactDescriptorMismatch(
                logicalID: documentBinding.logicalID
            )
        }
        let sourceBinding = try support.requiredArtifact(
            logicalID: context.sourceArtifactLogicalID,
            in: stageResult
        )
        guard sourceBinding.role == .output,
              sourceBinding.kind == .layout,
              [.gdsii, .oasis, .def].contains(sourceBinding.format) else {
            throw XcircuiteStageImportPlanningError.artifactDescriptorMismatch(
                logicalID: sourceBinding.logicalID
            )
        }
        var consumed = loaded.byteCount
        let documentBytes = try await support.loadVerified(
            documentBinding,
            maximumByteCount: support.remainingByteCount(
                maximum: request.editScope.budget.maximumPayloadByteCount,
                consumed: consumed
            )
        )
        consumed += UInt64(documentBytes.count)
        _ = try await support.loadVerified(
            sourceBinding,
            maximumByteCount: support.remainingByteCount(
                maximum: request.editScope.budget.maximumPayloadByteCount,
                consumed: consumed
            )
        )
        let document: LayoutDocument
        do {
            document = try LayoutDocumentSerializer().decodeDocument(Data(documentBytes))
        } catch {
            throw XcircuiteStageImportPlanningError.artifactDecodeFailed(
                logicalID: documentBinding.logicalID,
                reason: String(describing: error)
            )
        }
        let pdkFacetID = try PDKDatabaseFacet.process.designFacetID
        try support.requireFacetRoot(
            pdkFacetID,
            expectedRoot: context.sourcePDK.sourceRootDigest,
            snapshot: baseSnapshot
        )
        do {
            return try domainPlanner.compileImport(
                LayoutDatabaseImportRequest(
                    pdk: context.pdk,
                    sourcePDK: context.sourcePDK,
                    sourceArtifact: sourceBinding.reference,
                    document: document,
                    metadata: context.metadata,
                    segmentID: try DesignMutationPlanSegmentID(
                        rawValue: "stage-import-layout-physical"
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
}
