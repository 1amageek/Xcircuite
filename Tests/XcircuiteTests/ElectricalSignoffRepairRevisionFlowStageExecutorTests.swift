import DesignFlowKernel
import CircuiteFoundation
import ElectricalSignoffEngine
import Foundation
import LogicIR
import LogicDesignSerialization
import PDKCore
import PhysicalDesignCore
import Testing
import TimingCore
import ToolQualification
@testable import Xcircuite

@Suite("Electrical signoff repair revision")
struct ElectricalSignoffRepairRevisionFlowStageExecutorTests {
    @Test("selected repair candidate produces a new digest-bound physical revision", .timeLimit(.minutes(1)))
    func appliesSelectedCandidateAsImmutableRevision() async throws {
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "electrical-repair-revision-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            do {
                try FileManager.default.removeItem(at: root)
            } catch {
                Issue.record("Failed to remove temporary root: \(error)")
            }
        }
        let runID = "electrical-repair-revision-run"
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        _ = try await prepareTestRun(runID: runID, store: store)
        let snapshot = PhysicalDesignSnapshot(
            topCell: "top",
            die: PhysicalDesignSnapshot.Rect(x: 0, y: 0, width: 100_000, height: 100_000),
            core: PhysicalDesignSnapshot.Rect(x: 10_000, y: 10_000, width: 80_000, height: 80_000),
            rows: [PhysicalDesignSnapshot.Row(id: "row-0", originX: 10_000, originY: 10_000, siteWidth: 100, height: 1_000, siteCount: 800, siteName: "unit")],
            cells: [PhysicalDesignSnapshot.Cell(id: "U1", master: "INV_X1", x: 20_000, y: 10_000, width: 1_000, height: 1_000, placed: true)],
            pins: [PhysicalDesignSnapshot.Pin(id: "P1", cellID: "U1", name: "Y", x: 20_200, y: 10_200, netID: "N1", direction: "output", accessLayer: 2)],
            nets: [PhysicalDesignSnapshot.Net(id: "N1", pinIDs: ["P1"])]
        )
        let snapshotData = try PhysicalDesignJSONCodec().encode(snapshot)
        let layoutBinding = try writeFixture(
            snapshotData,
            path: ".xcircuite/input/layout.json",
            artifactID: "base-layout",
            kind: .layout,
            format: .json,
            root: root
        )
        let designBinding = try writeFixture(
            Data("{\"topDesignName\":\"top\"}".utf8),
            path: "inputs/design.json",
            artifactID: "design-input",
            kind: .netlist,
            format: .json,
            root: root
        )
        let constraintBinding = try writeFixture(
            Data("create_clock -name functional".utf8),
            path: "inputs/constraints.sdc",
            artifactID: "constraint-input",
            kind: .constraint,
            format: .sdc,
            root: root
        )
        let technology = """
        VERSION 5.8 ; UNITS DATABASE MICRONS 1000 ; END UNITS
        LAYER M1 TYPE ROUTING ; DIRECTION HORIZONTAL ; PITCH 0.2 ; OFFSET 0.1 ; WIDTH 0.1 ; SPACING 0.1 ; END M1
        SITE unit CLASS CORE ; SIZE 0.1 BY 1 ; SYMMETRY X Y ; END unit
        END LIBRARY
        """
        let cells = """
        VERSION 5.8 ; UNITS DATABASE MICRONS 1000 ; END UNITS
        MACRO INV_X1 CLASS CORE ; SIZE 1 BY 1 ; SYMMETRY X Y ; SITE unit ;
          PIN Y DIRECTION OUTPUT ; USE SIGNAL ; PORT LAYER M1 ; RECT 0.1 0.1 0.3 0.3 ; END END Y
        END INV_X1
        MACRO INV_X2 CLASS CORE ; SIZE 2 BY 1 ; SYMMETRY X Y ; SITE unit ;
          PIN Y DIRECTION OUTPUT ; USE SIGNAL ; PORT LAYER M1 ; RECT 0.5 0.1 0.7 0.3 ; END END Y
        END INV_X2
        END LIBRARY
        """
        let technologyBinding = try writeFixture(Data(technology.utf8), path: "inputs/technology.lef",
            artifactID: "technology-input", kind: .technology, format: .lef, root: root)
        let cellsBinding = try writeFixture(Data(cells.utf8), path: "inputs/cells.lef",
            artifactID: "cells-input", kind: .technology, format: .lef, root: root)
        let manifest = PDKManifest(processID: "fixture", version: "1", assets: [
            .init(assetID: "technology", role: .technology, path: "technology.lef",
                kind: .technology, format: .lef, sha256: technologyBinding.digest.hexadecimalValue,
                byteCount: Int64(technology.utf8.count)),
            .init(assetID: "cells", role: .cell, path: "cells.lef",
                kind: .technology, format: .lef, sha256: cellsBinding.digest.hexadecimalValue,
                byteCount: Int64(cells.utf8.count)),
        ], layers: [.init(layerID: "M1", name: "M1", number: 2, purpose: .metal, isRoutingLayer: true)],
            crossViewMappings: [
                .init(mappingID: "technology", view: .lef, assetID: "technology", layerIDs: ["M1"]),
                .init(mappingID: "cells", view: .lef, assetID: "cells",
                    physicalNames: ["INV_X1", "INV_X2"], layerIDs: ["M1"]),
            ])
        let pdkBinding = try writeFixture(PDKManifestCodec.encode(manifest),
            path: "inputs/pdk.json", artifactID: "pdk-input", kind: .technology, format: .json, root: root)
        let layoutDigest = layoutBinding.digest.hexadecimalValue
        let designDigest = designBinding.digest.hexadecimalValue
        let pdkDigest = pdkBinding.digest.hexadecimalValue
        let plan = ElectricalSignoffRepairPlan(
            runID: runID,
            designDigest: designDigest,
            layoutDigest: layoutDigest,
            pdkDigest: pdkDigest,
            candidates: [ElectricalSignoffRepairPlan.Candidate(
                candidateID: "repair-1",
                axis: .erc,
                cornerID: "typical",
                kind: "electrical-eco",
                entity: "U1",
                rationale: "Resize the selected device in a new revision.",
                actions: ["resize_cell"]
            )],
            sourceArtifactIDs: ["electrical-signoff-run-result"]
        )
        let planData = try JSONEncoder().encode(plan)
        let planBinding = try writeFixture(
            planData,
            path: ".xcircuite/repair-plan.json",
            artifactID: "electrical-signoff-repair-plan",
            kind: .report,
            format: .json,
            root: root
        )
        let designArtifact = try PhysicalDesignArtifactBinding(flowBinding: designBinding)
        let constraintArtifact = try PhysicalDesignArtifactBinding(flowBinding: constraintBinding)
        let pdkArtifact = try PhysicalDesignArtifactBinding(flowBinding: pdkBinding)
        let layoutArtifact = try PhysicalDesignArtifactBinding(flowBinding: layoutBinding)
        let physicalRequest = PhysicalDesignRequest(
            runID: runID,
            inputBindings: [designArtifact, constraintArtifact, pdkArtifact, layoutArtifact],
            design: LogicDesignReference(
                artifact: designBinding.reference,
                topDesignName: "top",
                designDigest: designDigest
            ),
            constraints: constraintArtifact,
            requestedModeIDs: ["functional"],
            pdk: try PDKReference(
                manifest: pdkBinding.reference,
                manifestLocator: try pdkBinding.localLocator(),
                processID: "fixture",
                version: "1"
            ),
            inputLayout: PhysicalDesignReference(
                layoutArtifact: layoutArtifact,
                topCell: "top",
                layoutDigest: layoutDigest
            ),
            stage: .timingECO,
            configuration: PhysicalDesignConfiguration(
                rowHeight: 1_000,
                siteWidth: 100,
                preferredRoutingLayers: [2],
                maximumRoutingLayer: 2,
                ecoAction: .resizeCell,
                ecoTargetCellID: "U1",
                ecoReplacementMaster: "INV_X2"
            ),
            processAssets: [
                "technology": try PhysicalDesignArtifactBinding(flowBinding: technologyBinding),
                "cells": try PhysicalDesignArtifactBinding(flowBinding: cellsBinding),
            ]
        )
        let request = XcircuiteElectricalRepairRevisionRequest(
            runID: runID,
            repairPlanArtifact: planBinding,
            selectedCandidateID: "repair-1",
            physicalDesignRequest: physicalRequest
        )
        let context = FlowExecutionContext(
            workspaceID: try FlowWorkspaceID(
                rawValue: (try await store.loadManifest()).identity.projectID
            ),
            runID: runID,
            infrastructure: store,
            toolRegistry: ToolRegistry(),
            healthResults: [:]
        )
        let executor = ElectricalSignoffRepairRevisionFlowStageExecutor(request: request)
        let result = try await executor.execute(
            stage: FlowStageDefinition(stageID: "electrical-signoff.repair-revision", displayName: "Electrical repair revision"),
            context: context
        )

        #expect(
            result.status == FlowStageStatus.succeeded,
            "Unexpected repair result diagnostics: \(result.diagnostics)"
        )
        for binding in result.artifacts {
            #expect(binding.reference.id == binding.availability.artifactID)
            let integrity = await store.verifyArtifact(binding)
            #expect(
                integrity.isVerified,
                "Expected exact artifact verification for \(binding.logicalID); issues: \(integrity.issues)"
            )
        }
        let wrapperBinding = try #require(
            result.artifacts.first { $0.logicalID == "electrical-signoff-repair-revision" }
        )
        let persisted = try JSONDecoder().decode(
            XcircuiteElectricalRepairRevisionResult.self,
            from: try await store.loadArtifactContent(for: wrapperBinding)
        )
        #expect(persisted.repairPlanArtifact == planBinding)
        #expect(persisted.producedDistinctLayoutDigest)
        #expect(persisted.rerunRequired)
        #expect(persisted.digestLineage.parentLayoutDigest == layoutDigest)
        #expect(persisted.digestLineage.newLayoutDigest != layoutDigest)
        #expect(persisted.digestLineage.designDigest == designDigest)
        #expect(persisted.digestLineage.pdkDigest == pdkDigest)
        let revision = try #require(persisted.physicalDesignResult.payload.physicalDesign)
        let revisionBinding = try #require(result.artifacts.first { $0.reference == revision.layoutArtifact.reference })
        let replacement = try PhysicalDesignJSONCodec().decode(PhysicalDesignSnapshot.self,
            from: await store.loadArtifactContent(for: revisionBinding))
        #expect(replacement.cells.first?.master == "INV_X2")
        #expect(replacement.cells.first?.width == 2_000)
        #expect(replacement.processManifest == pdkBinding.reference)
        #expect(replacement.processAssets["cells"] == cellsBinding.reference)
        #expect(replacement.nets == snapshot.nets)
    }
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
