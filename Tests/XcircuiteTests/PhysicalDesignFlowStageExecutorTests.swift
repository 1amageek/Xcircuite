import DesignFlowKernel
import DesignDatabaseCore
import LogicDesignDatabaseSchema
import PDKDesignDatabaseSchema
import PhysicalDesignDatabaseSchema
import StandardCellLibraryDesignDatabaseSchema
import CircuiteFoundation
import Foundation
import LogicIR
import PDKCore
import PhysicalDesignCore
import Testing
import ToolQualification
@testable import Xcircuite

@Suite("Physical design flow stage adapter")
struct PhysicalDesignFlowStageExecutorTests {
    @Test("floorplan adapter executes a native request and verifies immutable artifacts")
    func floorplanAdapterExecutes() async throws {
        let root = try makeRoot(name: "physical-design-adapter")
        defer { removeRoot(root) }
        let runID = "physical-design-adapter"
        let request = try makeRequest(
            root: root,
            runID: runID,
            topDesignName: "adapter_top",
            stage: .floorplan,
            snapshot: PhysicalDesignSnapshot(
                topCell: "adapter_top",
                cells: [PhysicalDesignSnapshot.Cell(id: "U1", master: "BUF_X1", width: 1000, height: 1000)]
            )
        )
        let requestURL = root.appending(path: "request.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try encoder.encode(request).write(to: requestURL, options: [.atomic])
        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: root)
        try await workspaceStore.createWorkspace()
        _ = try await prepareTestRun(runID: runID, store: workspaceStore)
        let manifest = try await workspaceStore.loadManifest()
        let context = FlowExecutionContext(
            workspaceID: try FlowWorkspaceID(rawValue: manifest.identity.projectID),
            runID: runID,
            infrastructure: workspaceStore,
            toolRegistry: ToolRegistry(),
            healthResults: [:]
        )

        let result = try await PhysicalDesignFlowStageExecutor.local(
            stageID: "physical.floorplan",
            requestInput: .path(requestURL.path)
        ).execute(
            stage: FlowStageDefinition(stageID: "physical.floorplan", displayName: "Floorplan"),
            context: context
        )

        #expect(result.status == .succeeded)
        #expect(result.artifacts.count == 6)
        #expect(result.artifacts.contains { $0.artifactID == "physical.floorplan-request" })
        #expect(result.artifacts.contains { $0.artifactID == "physical.floorplan-domain-result" })
        #expect(result.gates.contains { $0.gateID == "artifact-integrity" && $0.status == .passed })
        await expectVerified(result.artifacts, using: context.infrastructure)
    }

    @Test("adapter blocks a request sent to the wrong physical stage")
    func stageMismatchIsBlocked() async throws {
        let root = try makeRoot(name: "physical-design-stage-mismatch")
        defer { removeRoot(root) }
        let runID = "physical-design-stage-mismatch"
        let request = try makeRequest(
            root: root,
            runID: runID,
            topDesignName: "adapter_top",
            stage: .placement,
            snapshot: PhysicalDesignSnapshot(topCell: "adapter_top")
        )
        let requestURL = root.appending(path: "request.json")
        try JSONEncoder().encode(request).write(to: requestURL, options: [.atomic])
        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: root)
        try await workspaceStore.createWorkspace()
        _ = try await prepareTestRun(runID: runID, store: workspaceStore)
        let manifest = try await workspaceStore.loadManifest()
        let context = FlowExecutionContext(
            workspaceID: try FlowWorkspaceID(rawValue: manifest.identity.projectID),
            runID: runID,
            infrastructure: workspaceStore,
            toolRegistry: ToolRegistry(),
            healthResults: [:]
        )

        let result = try await PhysicalDesignFlowStageExecutor.local(
            stageID: "physical.floorplan",
            requestInput: .path(requestURL.path)
        ).execute(
            stage: FlowStageDefinition(stageID: "physical.floorplan", displayName: "Floorplan"),
            context: context
        )

        #expect(result.status == .blocked)
        #expect(result.diagnostics.contains { $0.code == "PHYSICAL_DESIGN_STAGE_MISMATCH" })
    }

    @Test("physical review persists a packet and resumes through the flow approval gate")
    func physicalReviewApprovalResumesFlow() async throws {
        let root = try makeRoot(name: "physical-design-review-resume")
        defer { removeRoot(root) }
        let runID = "physical-design-review-resume"
        let request = try makeRequest(
            root: root,
            runID: runID,
            topDesignName: "review_top",
            stage: .floorplan,
            snapshot: PhysicalDesignSnapshot(
                topCell: "review_top",
                cells: [PhysicalDesignSnapshot.Cell(id: "U1", master: "BUF_X1", width: 1000, height: 1000)]
            )
        )
        let requestURL = root.appending(path: "request.json")
        try JSONEncoder().encode(request).write(to: requestURL, options: [.atomic])
        let manifestPath = "runs/\(runID)/physical-design/floorplan/run-manifest.json"
        let executors: [any FlowStageExecutor] = [
            PhysicalDesignFlowStageExecutor.local(
                stageID: "physical.floorplan",
                requestInput: .path(requestURL.path)
            ),
            PhysicalDesignReviewFlowStageExecutor(
                manifestInput: .path(manifestPath)
            )
        ]
        let stages = [
            FlowStageDefinition(stageID: "physical.floorplan", displayName: "Floorplan"),
            FlowStageDefinition(
                stageID: "physical.review",
                displayName: "Physical Design Review",
                requiresApproval: true
            )
        ]
        let workspaceStore = try XcircuiteWorkspaceStore(projectRoot: root)
        try await workspaceStore.createWorkspace()
        let manifest = try await workspaceStore.loadManifest()
        let workspaceID = try FlowWorkspaceID(rawValue: manifest.identity.projectID)
        let operation = FlowOperationRequest(
            workspaceID: workspaceID,
            runID: runID,
            intent: "Run physical design and obtain human review.",
            stages: stages
        )
        let orchestrator = DefaultFlowOrchestrator(
            infrastructure: workspaceStore,
            ledgerPersistence: workspaceStore,
            producer: try ProducerIdentity(
                kind: .library,
                identifier: "XcircuiteTests",
                version: "1.0.0"
            ),
            progressStore: FlowRunProgressStore(persistence: workspaceStore)
        )
        let reviewBundler = DefaultFlowRunReviewBundler(
            loader: workspaceStore,
            persistence: workspaceStore
        )
        let ledgerInspector = DefaultFlowRunLedgerInspector(reviewBundler: reviewBundler)
        let initial = try await orchestrator.run(
            request: operation,
            toolRegistry: ToolRegistry(),
            healthResults: [:],
            executors: executors
        )
        #expect(
            initial.status == .blocked,
            "Unexpected physical review run result: \(initial.stages)"
        )
        #expect(initial.stages.last?.artifacts.contains { $0.artifactID == "physical-design-review-packet" } == true)
        #expect(initial.stages.last?.gates.contains { $0.gateID == "approval" && $0.status == .incomplete } == true)

        _ = try await DefaultFlowGateApprovalRecorder(
            loader: workspaceStore,
            inspector: ledgerInspector,
            approvalPersistence: workspaceStore,
            artifactLocationValidator: DefaultFlowRunArtifactLocationValidator(storagePrefix: ".xcircuite")
        ).recordApproval(
            FlowGateApprovalRequest(
                workspaceID: workspaceID,
                runID: runID,
                stageID: "physical.review",
                verdict: .approved,
                reviewer: "human-reviewer",
                note: "Reviewed immutable layout revision and design diff."
            )
        )
        let resumed = try await DefaultFlowRunResumer(
            loader: workspaceStore,
            orchestrator: orchestrator,
            inspector: ledgerInspector,
            artifactPersistence: workspaceStore,
            artifactLocationValidator: DefaultFlowRunArtifactLocationValidator(storagePrefix: ".xcircuite")
        ).resumeRun(
            request: FlowRunResumeRequest(workspaceID: workspaceID, runID: runID),
            toolRegistry: ToolRegistry(),
            healthResults: [:],
            executors: executors
        )
        #expect(resumed.result.status == .succeeded)
        #expect(resumed.result.stages.last?.gates.contains { $0.gateID == "approval" && $0.status == .passed } == true)
        #expect(resumed.summary.approvalCount == 1)
    }

    @Test("exact process sources survive host binding and canonical resume", arguments: ["retained", "replacement", "changed-source"])
    func exactProcessHandoff(mode: String) async throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let root = try makeRoot(name: "physical-source-handoff")
        defer { removeRoot(root) }
        let runID = "source-handoff"
        let prepared = try makeSourceBoundFloorplanRequest(root: root, runID: runID)
        var template = prepared.request
        let cells = prepared.cellLEF
        let cell = prepared.cell
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        _ = try await prepareTestRun(runID: runID, store: store)
        let workspace = try await store.loadManifest()
        let context = FlowExecutionContext(workspaceID: try .init(rawValue: workspace.identity.projectID), runID: runID, infrastructure: store, toolRegistry: ToolRegistry(), healthResults: [:])
        let requestURL = root.appending(path: "request.json")
        try encoder.encode(template).write(to: requestURL)
        let floorplan = try await PhysicalDesignFlowStageExecutor.local(stageID: "physical.floorplan", requestInput: .path(requestURL.path)).execute(
            stage: .init(stageID: "physical.floorplan", displayName: "Floorplan"), context: context)
        #expect(floorplan.status == .succeeded, "\(floorplan.diagnostics)")
        let domainBinding = try #require(floorplan.artifacts.first { $0.artifactID == "physical.floorplan-domain-result" })
        let domain = try decoder.decode(PhysicalDesignResult.self, from: await store.loadArtifactContent(for: domainBinding))
        let revision = try #require(domain.payload.physicalDesign)
        let originalSources = template.processAssets
        template.stage = .placement
        template.inputLayout = mode == "retained" ? revision : nil
        if mode == "retained" {
            template.initialSnapshot = nil
            template.inputBindings.append(revision.layoutArtifact)
            template.inputs.append(revision.layoutArtifact.reference)
        }
        if mode == "changed-source" {
            let changed = try PhysicalDesignArtifactBinding(flowBinding: writeFixture(Data((cells + "\n# changed bytes").utf8), path: "inputs/changed.lef", artifactID: "changed-cells", kind: .technology, format: .lef, root: root))
            template.processAssets["cells"] = changed
            template.inputBindings = template.inputBindings.filter { $0 != cell } + [changed]
            template.inputs = template.inputBindings.map(\.reference)
        }
        try encoder.encode(template).write(to: requestURL)
        let placement = try await PhysicalDesignFlowStageExecutor.local(stageID: "physical.place", requestInput: .path(requestURL.path),
            inputLayoutInput: mode == "retained" ? nil : .artifact(try revision.layoutArtifact.flowBinding())).execute(
                stage: .init(stageID: "physical.place", displayName: "Place"), context: context)
        if mode == "changed-source" {
            #expect(placement.status == .blocked, "\(placement.diagnostics)")
            #expect(!placement.artifacts.contains { $0.path.hasSuffix("revision.json") })
        } else {
            #expect(placement.status == .succeeded, "\(placement.diagnostics)")
            let bound = try #require(placement.artifacts.first { $0.artifactID == "physical.place-request" })
            let request = try decoder.decode(PhysicalDesignRequest.self, from: await store.loadArtifactContent(for: bound))
            #expect(request.processAssets == originalSources && request.initialSnapshot == nil)
            #expect(request.inputLayout?.layoutArtifact.reference == revision.layoutArtifact.reference)
            #expect(request.inputLayout?.layoutArtifact.logicalID == revision.layoutArtifact.logicalID)
            #expect(request.inputLayout?.layoutArtifact.path == revision.layoutArtifact.path)
            #expect(request.inputs.contains(revision.layoutArtifact.reference))
            #expect(revision.layoutArtifact.logicalID == "physical.floorplan.snapshot")
            let resultBinding = try #require(placement.artifacts.first { $0.artifactID == "physical.place-domain-result" })
            let result = try decoder.decode(PhysicalDesignResult.self, from: await store.loadArtifactContent(for: resultBinding))
            let output = try #require(result.payload.physicalDesign)
            let snapshot = try decoder.decode(PhysicalDesignSnapshot.self, from: await store.loadArtifactContent(for: output.layoutArtifact.flowBinding()))
            #expect(snapshot.processAssets == originalSources.mapValues(\.reference))
            #expect(snapshot.cells.first?.placed == true)
            await expectVerified(placement.artifacts, using: store)
        }
    }

    @Test("actual native physical artifacts compile canonical state or refuse a stale gate root", arguments: ["valid", "stale-gate"])
    func nativePhysicalStageOutputCompilesCanonicalCandidate(mode: String) async throws {
        let root = try makeRoot(name: "native-physical-import")
        defer { removeRoot(root) }
        let runID = "native-physical-import"
        let physical = try makeSourceBoundFloorplanRequest(root: root, runID: runID).request
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        _ = try await prepareTestRun(runID: runID, store: store)
        let workspace = try await store.loadManifest()
        let requestURL = root.appending(path: "request.json")
        let codec = PhysicalDesignJSONCodec()
        try codec.encode(physical).write(to: requestURL)
        let context = FlowExecutionContext(workspaceID: try .init(rawValue: workspace.identity.projectID),
            runID: runID, infrastructure: store, toolRegistry: ToolRegistry(), healthResults: [:])
        let produced = try await PhysicalDesignFlowStageExecutor.local(stageID: "physical.floorplan",
            requestInput: .path(requestURL.path)).execute(
                stage: .init(stageID: "physical.floorplan", displayName: "Floorplan"), context: context)
        #expect(produced.status == .succeeded, "\(produced.diagnostics)")
        let resultBinding = try #require(produced.artifacts.first { $0.logicalID == "physical.floorplan-domain-result" })
        let domain = try codec.decode(PhysicalDesignResult.self, from: await store.loadArtifactContent(for: resultBinding))
        let proposed = try #require(domain.payload.physicalDesign)
        let rawSnapshotBinding = try #require(produced.artifacts.first { $0.reference == proposed.layoutArtifact.reference })
        let rawSnapshot = try await store.loadArtifactContent(for: rawSnapshotBinding)
        let original = try codec.decode(PhysicalDesignSnapshot.self, from: rawSnapshot)
        let originalDEF = try #require(produced.artifacts.first { $0.reference.descriptor.format == .def })
        let originalDEFBytes = try await store.loadArtifactContent(for: originalDEF)
        let manifestBinding = try #require(produced.artifacts.first { $0.reference == domain.payload.runManifest?.reference })
        let requestBinding = try #require(produced.artifacts.first { $0.logicalID == "physical.floorplan-request" })
        let gate = try LogicDatabaseFacet.gate.designFacetID
        let pdk = try PDKDatabaseFacet.process.designFacetID
        let library = try StandardCellLibraryDatabaseFacet.library.designFacetID
        let rootDigest = originalDEF.reference.digest
        let base = try StageImportSnapshot(facetRoots: [
            DesignFacetRoot(facetID: gate, digest: rootDigest),
            DesignFacetRoot(facetID: pdk, digest: rootDigest),
            DesignFacetRoot(facetID: library, digest: rootDigest)])
        let stale = rawSnapshotBinding.reference.digest
        let importContext = XcircuitePhysicalStageImportContext(
            sourceLogic: .init(sourceRevision: base.revision, sourceFacet: .gate,
                sourceRootDigest: mode == "stale-gate" ? stale : rootDigest),
            sourcePDK: try .init(sourceRevision: base.revision, sourceRootDigest: rootDigest),
            sourceLibrary: try .init(sourceRevision: base.revision, sourceRootDigest: rootDigest),
            resultLogicalID: resultBinding.logicalID, requestLogicalID: requestBinding.logicalID,
            snapshotLogicalID: rawSnapshotBinding.logicalID, defLogicalID: originalDEF.logicalID,
            manifestLogicalID: manifestBinding.logicalID, maximumSourceByteCount: 1_048_576,
            maximumGeometryRecordCount: 4096, maximumDEFByteCount: 1_048_576)
        let contextArtifact = try writeFixture(JSONEncoder().encode(importContext),
            path: "inputs/import-context.json", artifactID: "physical-import-context",
            kind: .request, format: .json, root: root)
        let request = XcircuiteMutationPlanCompilationRequest(editScope: try .init(
            targetMountID: XcircuiteDatabaseMountID(rawValue: "physical"), databaseID: base.revision.databaseID,
            baseRevision: base.revision, dependencyRootDigest: base.dependencyRootDigest,
            semanticGraphDigest: base.semanticDependencyGraphDigest,
            resolutionEvidenceDigest: rootDigest, operationID: DesignDatabaseOperationID(rawValue: "import-physical"),
            budget: XcircuiteDesignEditBudget(maximumPayloadByteCount: 1_048_576,
                maximumPrimitiveMutationCount: 64, maximumValidationWorkUnitCount: 4096)),
            sourceReferences: [.init(refID: "physical-import-context",
                kind: XcircuitePhysicalDesignImportPlanner.inputSchemaID,
                artifactID: contextArtifact.reference.id.description)],
            mutationInputArtifact: contextArtifact, designSchemaBundleDigest: base.designSchemaBundleDigest,
            parameterHints: [:])
        let importer = XcircuitePhysicalDesignImportPlanner(inputReader: store)
        if mode == "stale-gate" {
            await #expect(throws: XcircuiteStageImportPlanningError.facetRootMismatch(
                facetID: gate, expected: stale, actual: rootDigest)) {
                _ = try await importer.compileImportMutationPlan(stageResult: produced,
                    request: request, baseSnapshot: DesignReadSnapshotView(base))
            }
        } else {
            let plan = try await importer.compileImportMutationPlan(stageResult: produced,
                request: request, baseSnapshot: DesignReadSnapshotView(base))
            let segment = try #require(plan.segments.first)
            let canonical = try PhysicalDatabaseCanonicalCodec.decode(Data(segment.payload))
            #expect(plan.baseRevision == base.revision)
            #expect(plan.segments.count == 1 && segment.targetFacet.rawValue == "physical.implementation")
            #expect(canonical.snapshot.processManifest == original.processManifest)
            #expect(canonical.snapshot.processAssets == original.processAssets)
            #expect(canonical.snapshot.processAssets == physical.processAssets.mapValues(\.reference))
            #expect(canonical.snapshot.cells == original.cells)
            #expect(canonical.snapshot.die == original.die && canonical.snapshot.core == original.core)
            #expect(canonical.sourceArtifact.id == originalDEF.reference.id)
            #expect(canonical.sourceArtifact.descriptor.role == .input)
            let mappingJSON = try #require(canonical.metadata[XcircuitePhysicalDesignImportPlanner.purposeMappingMetadataKey])
            let mapping = try JSONDecoder().decode(XcircuitePhysicalPurposeBindingEvidence.self,
                from: Data(mappingJSON.utf8))
            #expect(mapping.producerDEF == originalDEF.reference)
            #expect(mapping.producerDEF.descriptor.role == .output)
            #expect(mapping.canonicalInputDEF == canonical.sourceArtifact)
            #expect(mapping.originalSnapshot == rawSnapshotBinding.reference)
        }
        #expect(try await store.loadArtifactContent(for: rawSnapshotBinding) == rawSnapshot)
        #expect(try await store.loadArtifactContent(for: originalDEF) == originalDEFBytes)
        await expectVerified(produced.artifacts, using: store)
        _ = await base.close()
    }

    private func makeSourceBoundFloorplanRequest(root: URL, runID: String) throws
        -> (request: PhysicalDesignRequest, cell: PhysicalDesignArtifactBinding, cellLEF: String) {
        var template = try makeRequest(root: root, runID: runID, topDesignName: "source_top", stage: .floorplan,
            snapshot: .init(topCell: "source_top", cells: [.init(id: "U1", master: "BUF_EXACT", width: 1000, height: 1000)]))
        let technology = "VERSION 5.8 ; UNITS DATABASE MICRONS 1000 ; END UNITS LAYER metal TYPE ROUTING ; DIRECTION HORIZONTAL ; PITCH 0.2 ; OFFSET 0.1 ; WIDTH 0.1 ; SPACING 0.1 ; END metal SITE unit CLASS CORE ; SIZE 1 BY 1 ; SYMMETRY X Y ; END unit END LIBRARY"
        let cells = "VERSION 5.8 ; UNITS DATABASE MICRONS 1000 ; END UNITS MACRO BUF_EXACT CLASS CORE ; SIZE 1 BY 1 ; SYMMETRY X Y ; SITE unit ; END BUF_EXACT END LIBRARY"
        let tech = try PhysicalDesignArtifactBinding(flowBinding: writeFixture(Data(technology.utf8), path: "inputs/tech.lef", artifactID: "tech", kind: .technology, format: .lef, root: root))
        let cell = try PhysicalDesignArtifactBinding(flowBinding: writeFixture(Data(cells.utf8), path: "inputs/cells.lef", artifactID: "cells", kind: .technology, format: .lef, root: root))
        let process = PDKManifest(processID: "fixture-130nm", version: "1", assets: [
            .init(assetID: "tech", role: .technology, path: "tech.lef", kind: .technology, format: .lef, sha256: tech.reference.digest.hexadecimalValue, byteCount: Int64(technology.utf8.count)),
            .init(assetID: "cells", role: .cell, path: "cells.lef", kind: .technology, format: .lef, sha256: cell.reference.digest.hexadecimalValue, byteCount: Int64(cells.utf8.count))
        ], layers: [.init(layerID: "metal", name: "metal", number: 2, purpose: .metal, isRoutingLayer: true)], crossViewMappings: [
            .init(mappingID: "tech", view: .lef, assetID: "tech", layerIDs: ["metal"]),
            .init(mappingID: "cells", view: .lef, assetID: "cells", physicalNames: ["BUF_EXACT"], layerIDs: ["metal"])
        ])
        let pdkFlow = try writeFixture(try PDKManifestCodec.encode(process), path: "inputs/process.json", artifactID: "process", kind: .technology, format: .json, root: root)
        let pdk = try PhysicalDesignArtifactBinding(logicalID: "inputs/process.json", reference: pdkFlow.reference, availability: pdkFlow.availability)
        template = PhysicalDesignRequest(runID: runID, inputBindings: [try template.requireBinding(for: template.design.artifact), template.constraints, pdk],
            design: template.design, constraints: template.constraints, requestedModeIDs: template.requestedModeIDs,
            pdk: .init(manifest: pdk.reference, manifestLocator: try pdkFlow.localLocator(), processID: "fixture-130nm", version: "1", digest: pdk.reference.digest.hexadecimalValue),
            configuration: template.configuration, initialSnapshot: template.initialSnapshot, processAssets: ["tech": tech, "cells": cell])
        template.configuration.rowHeight = 1000
        template.configuration.siteWidth = 1000
        template.configuration.preferredRoutingLayers = [2]
        template.configuration.maximumRoutingLayer = 2
        return (template, cell, cells)
    }

    private func makeRequest(
        root: URL,
        runID: String,
        topDesignName: String,
        stage: PhysicalDesignStage,
        snapshot: PhysicalDesignSnapshot
    ) throws -> PhysicalDesignRequest {
        let design = try writeFixture(
            Data("{\"topDesignName\":\"\(topDesignName)\"}".utf8),
            path: "inputs/design.json",
            artifactID: "physical-design-logic-input",
            kind: .netlist,
            format: .json,
            root: root
        )
        let constraints = try writeFixture(
            Data("create_clock -name func".utf8),
            path: "inputs/constraints.sdc",
            artifactID: "physical-design-constraints-input",
            kind: .constraint,
            format: .sdc,
            root: root
        )
        let pdk = try writeFixture(
            Data("{\"processID\":\"fixture-130nm\",\"version\":\"1\"}".utf8),
            path: "inputs/pdk.json",
            artifactID: "physical-design-pdk-input",
            kind: .technology,
            format: .json,
            root: root
        )
        let designBinding = try PhysicalDesignArtifactBinding(flowBinding: design)
        let constraintsBinding = try PhysicalDesignArtifactBinding(flowBinding: constraints)
        let pdkBinding = try PhysicalDesignArtifactBinding(flowBinding: pdk)
        return PhysicalDesignRequest(
            runID: runID,
            inputBindings: [designBinding, constraintsBinding, pdkBinding],
            design: LogicDesignReference(
                artifact: design.reference,
                topDesignName: topDesignName,
                designDigest: design.digest.hexadecimalValue
            ),
            constraints: constraintsBinding,
            requestedModeIDs: ["func"],
            pdk: PDKReference(
                manifest: pdk.reference,
                manifestLocator: try pdk.localLocator(),
                processID: "fixture-130nm",
                version: "1",
                digest: pdk.digest.hexadecimalValue
            ),
            stage: stage,
            initialSnapshot: snapshot
        )
    }

    private func writeFixture(
        _ data: Data,
        path: String,
        artifactID: String,
        kind: ArtifactKind,
        format: ArtifactFormat,
        root: URL
    ) throws -> FlowArtifactBinding {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
        return try StageArtifactReferenceBuilder().reference(
            for: url,
            projectRoot: root,
            artifactID: artifactID,
            role: .input,
            kind: kind,
            format: format
        )
    }

    private func expectVerified(
        _ artifacts: [FlowArtifactBinding],
        using infrastructure: any FlowRunInfrastructure
    ) async {
        for artifact in artifacts {
            let integrity = await infrastructure.verifyArtifact(artifact)
            #expect(
                integrity.isVerified,
                "Expected exact artifact verification for \(artifact.logicalID); issues: \(integrity.issues)"
            )
        }
    }

    private func makeRoot(name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func removeRoot(_ root: URL) {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove temporary root: \(error)")
        }
    }

}
