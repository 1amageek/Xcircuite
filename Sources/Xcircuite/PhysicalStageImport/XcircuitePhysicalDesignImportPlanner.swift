import CircuiteFoundation
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import LogicDesignDatabaseSchema
import PDKDesignDatabaseSchema
import PhysicalDesignCore
import PhysicalDesignDatabaseSchema
import StandardCellLibraryDesignDatabaseSchema

public struct XcircuitePhysicalDesignImportPlanner: XcircuiteDesignImportPlanning {
    public static let inputSchemaID = "stage-import.physical.v1"
    public static let purposeMappingMetadataKey = "xcircuite.physical.stage-import.purpose-mapping"
    private let support: XcircuiteStageImportPlanningSupport
    private let exporter: any PhysicalDesignStandardLayoutExporting

    public init(inputReader: any XcircuiteMutationInputReading,
                exporter: any PhysicalDesignStandardLayoutExporting = NativePhysicalDesignStandardLayoutExporter()) {
        support = XcircuiteStageImportPlanningSupport(inputReader: inputReader)
        self.exporter = exporter
    }

    public func compileImportMutationPlan(stageResult: FlowStageResult,
        request: XcircuiteMutationPlanCompilationRequest,
        baseSnapshot: DesignReadSnapshotView) async throws -> DesignMutationPlan {
        guard stageResult.status == .succeeded else {
            throw XcircuitePhysicalStageImportError.unsuccessfulStage(stageResult.stageID)
        }
        let loaded = try await support.loadContext(XcircuitePhysicalStageImportContext.self,
            inputSchemaID: Self.inputSchemaID, request: request)
        let context = loaded.value
        guard context.schemaVersion == XcircuitePhysicalStageImportContext.currentSchemaVersion else {
            throw XcircuiteStageImportPlanningError.invalidContextSchemaVersion(
                expected: XcircuitePhysicalStageImportContext.currentSchemaVersion, actual: context.schemaVersion)
        }
        try requireExactSourceScope(context, request: request, snapshot: baseSnapshot)
        let ids = [context.resultLogicalID, context.requestLogicalID, context.snapshotLogicalID,
                   context.defLogicalID, context.manifestLogicalID]
        guard ids.allSatisfy({ !$0.isEmpty }), Set(ids).count == ids.count else {
            throw XcircuiteStageImportPlanningError.invalidContextField("Physical import artifact logical IDs")
        }
        let resultBinding = try binding(context.resultLogicalID, stageResult, role: .output, kind: .report, format: .json)
        let requestBinding = try binding(context.requestLogicalID, stageResult, role: .input, kind: .request, format: .json)
        let snapshotBinding = try binding(context.snapshotLogicalID, stageResult, role: .output, kind: .layout, format: .json)
        let defBinding = try binding(context.defLogicalID, stageResult, role: .output, kind: .layout, format: .def)
        let manifestBinding = try binding(context.manifestLogicalID, stageResult, role: .output, kind: .report, format: .json)
        var consumed = loaded.byteCount
        func read(_ binding: FlowArtifactBinding) async throws -> Data {
            let bytes = try await support.loadVerified(binding,
                maximumByteCount: support.remainingByteCount(
                    maximum: request.editScope.budget.maximumPayloadByteCount, consumed: consumed))
            consumed += UInt64(bytes.count)
            return Data(bytes)
        }
        let codec = PhysicalDesignJSONCodec()
        let resultBytes = try await read(resultBinding)
        let result = try codec.decode(PhysicalDesignResult.self, from: resultBytes)
        let physicalRequestBytes = try await read(requestBinding)
        let physicalRequest = try codec.decode(PhysicalDesignRequest.self, from: physicalRequestBytes)
        let snapshotBytes = try await read(snapshotBinding)
        let snapshot = try codec.decode(PhysicalDesignSnapshot.self, from: snapshotBytes)
        let originalDEF = try await read(defBinding)
        let manifestBytes = try await read(manifestBinding)
        let manifest = try codec.decode(PhysicalDesignRunManifest.self, from: manifestBytes)
        try requirePairing(result: result, request: physicalRequest, snapshot: snapshot,
            manifest: manifest, snapshotBinding: snapshotBinding, defBinding: defBinding,
            manifestBinding: manifestBinding, stageResult: stageResult)
        let sourceBudget = min(context.maximumSourceByteCount, try support.remainingByteCount(
            maximum: request.editScope.budget.maximumPayloadByteCount, consumed: consumed))
        let sources = XcircuitePhysicalStageImportArtifactStore(reader: support.inputReader,
            declared: physicalRequest.inputBindings, maximumByteCount: sourceBudget)
        let expectedDEF = try await exporter.exportDEF(snapshot: snapshot, request: physicalRequest,
            artifactStore: sources, limits: PhysicalDesignStandardLayoutExportLimits(
                maximumInputByteCount: sourceBudget,
                maximumGeometryRecordCount: context.maximumGeometryRecordCount,
                maximumOutputByteCount: context.maximumDEFByteCount))
        guard originalDEF == expectedDEF else { throw XcircuitePhysicalStageImportError.snapshotDEFPairingMismatch }

        // Canonical state excludes observations, while the original retained snapshot
        // stays untouched in import evidence. Every physical/process field survives.
        var canonical = snapshot
        var separated: [String] = []
        if var implementation = canonical.implementationState {
            if implementation.placementProof != nil { separated.append("implementationState.placementProof") }
            if implementation.routingEvidence != nil { separated.append("implementationState.routingEvidence") }
            if !implementation.repairProofs.isEmpty { separated.append("implementationState.repairProofs") }
            implementation.placementProof = nil; implementation.routingEvidence = nil
            implementation.repairProofs = []; canonical.implementationState = implementation
        }
        let purpose = ArtifactReference(id: defBinding.reference.id,
            descriptor: ArtifactDescriptor(role: .input, kind: .layout, format: .def))
        let mapping = XcircuitePhysicalPurposeBindingEvidence(producerDEF: defBinding.reference,
            canonicalInputDEF: purpose, originalSnapshot: snapshotBinding.reference,
            separatedObservationFields: separated)
        var metadata = context.metadata
        guard metadata[Self.purposeMappingMetadataKey] == nil else {
            throw XcircuitePhysicalStageImportError.metadataCollision(Self.purposeMappingMetadataKey)
        }
        let mappingEncoder = JSONEncoder(); mappingEncoder.outputFormatting = [.sortedKeys]
        metadata[Self.purposeMappingMetadataKey] = String(decoding: try mappingEncoder.encode(mapping), as: UTF8.self)
        let state = try PhysicalDatabaseState(sourceLogic: context.sourceLogic,
            sourcePDK: context.sourcePDK, sourceLibrary: context.sourceLibrary,
            sourceArtifact: purpose, snapshot: canonical, metadata: metadata)
        return try PhysicalDatabaseMutationPlanCompiler().compile(state,
            segmentID: DesignMutationPlanSegmentID(rawValue: "stage-import-physical-implementation"),
            databaseID: request.editScope.databaseID, baseRevision: request.editScope.baseRevision,
            designSchemaBundleDigest: request.designSchemaBundleDigest,
            dependencyRootDigest: request.editScope.dependencyRootDigest,
            semanticDependencyGraphDigest: request.editScope.semanticGraphDigest,
            sourceEvidenceDigest: support.sourceEvidenceDigest(for: stageResult))
    }

    private func binding(_ id: String, _ result: FlowStageResult, role: ArtifactRole,
                         kind: ArtifactKind, format: ArtifactFormat) throws -> FlowArtifactBinding {
        let value = try support.requiredArtifact(logicalID: id, in: result)
        guard value.role == role, value.kind == kind, value.format == format else {
            throw XcircuiteStageImportPlanningError.artifactDescriptorMismatch(logicalID: id)
        }
        return value
    }

    private func requireExactSourceScope(_ context: XcircuitePhysicalStageImportContext,
        request: XcircuiteMutationPlanCompilationRequest, snapshot: DesignReadSnapshotView) throws {
        try context.sourceLogic.validate(); try context.sourcePDK.validate(); try context.sourceLibrary.validate()
        guard context.sourceLogic.sourceFacet == .gate,
              snapshot.revision == request.editScope.baseRevision,
              context.sourceLogic.sourceRevision == snapshot.revision,
              context.sourcePDK.sourceRevision == snapshot.revision,
              context.sourceLibrary.sourceRevision == snapshot.revision else {
            throw XcircuitePhysicalStageImportError.sourceScopeMismatch("Exact gate/PDK/library base revision")
        }
        try support.requireFacetRoot(context.sourceLogic.sourceFacet.designFacetID,
            expectedRoot: context.sourceLogic.sourceRootDigest, snapshot: snapshot)
        try support.requireFacetRoot(context.sourcePDK.sourceFacet.designFacetID,
            expectedRoot: context.sourcePDK.sourceRootDigest, snapshot: snapshot)
        try support.requireFacetRoot(context.sourceLibrary.sourceFacet.designFacetID,
            expectedRoot: context.sourceLibrary.sourceRootDigest, snapshot: snapshot)
    }

    private func requirePairing(result: PhysicalDesignResult, request: PhysicalDesignRequest,
        snapshot: PhysicalDesignSnapshot, manifest: PhysicalDesignRunManifest,
        snapshotBinding: FlowArtifactBinding, defBinding: FlowArtifactBinding,
        manifestBinding: FlowArtifactBinding, stageResult: FlowStageResult) throws {
        guard result.status == .completed, manifest.status == .completed,
              manifest.schemaVersion == PhysicalDesignRunManifest.currentSchemaVersion,
              result.runID == request.runID, manifest.runID == request.runID,
              manifest.stage == request.stage,
              manifest.design == request.design, manifest.pdk == request.pdk,
              manifest.processAssets == request.processAssets,
              manifest.constraints == request.constraints,
              result.payload.runManifest?.reference == manifestBinding.reference,
              let proposed = result.payload.physicalDesign,
              proposed.layoutArtifact.reference == snapshotBinding.reference,
              manifest.proposedLayout == proposed,
              proposed.layoutDigest.lowercased() == snapshotBinding.reference.digest.hexadecimalValue,
              proposed.topCell == snapshot.topCell, request.design.topDesignName == snapshot.topCell,
              snapshot.validationDiagnostics().isEmpty, manifest.validationDiagnostics().isEmpty,
              result.artifacts.contains(defBinding.reference),
              manifest.artifacts.contains(where: { $0.reference == defBinding.reference }),
              result.artifacts.contains(snapshotBinding.reference),
              manifest.artifacts.contains(where: { $0.reference == snapshotBinding.reference }),
              Set(result.artifacts).count == result.artifacts.count,
              result.artifacts.allSatisfy({ reference in stageResult.artifacts.contains(where: { $0.reference == reference }) }) else {
            throw XcircuitePhysicalStageImportError.retainedResultMismatch("Result/request/manifest/snapshot/DEF")
        }
    }
}
