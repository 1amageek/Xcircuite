import CircuiteFoundation
import CircuiteFoundationCrypto
import DFTCore
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import LayoutCore
import LayoutIO
import LogicDesignDatabaseSchema
import PDKCore
import PDKDesignDatabaseSchema
import StandardCellLibraryDesignDatabaseSchema
import Testing
@testable import Xcircuite

@Suite("Stage import planning support")
struct XcircuiteStageImportPlanningSupportTests {
    @Test("stage evidence identity is stable across artifact relocation")
    func evidenceDigestExcludesAvailability() throws {
        let content = Data("layout-output".utf8)
        let first = try fixtureArtifactBinding(
            artifactID: "layout-output",
            path: "runs/a/layout.oas",
            kind: .layout,
            format: .oasis,
            sha256: fixtureSHA256(data: content),
            byteCount: UInt64(content.count),
            role: .output
        )
        let relocated = try FlowArtifactBinding(
            logicalID: first.logicalID,
            reference: first.reference,
            availability: .local(
                artifactID: first.reference.id,
                rootID: try ArtifactRootID(rawValue: "relocated-workspace"),
                relativePath: try ArtifactRelativePath(
                    segments: ["cache", "layout.oas"]
                )
            )
        )
        let support = XcircuiteStageImportPlanningSupport(
            inputReader: StageImportFixedReader(bytes: [])
        )

        let firstDigest = try support.sourceEvidenceDigest(
            for: FlowStageResult(
                stageID: "layout.command",
                status: .succeeded,
                artifacts: [first]
            )
        )
        let relocatedDigest = try support.sourceEvidenceDigest(
            for: FlowStageResult(
                stageID: "layout.command",
                status: .succeeded,
                artifacts: [relocated]
            )
        )

        #expect(firstDigest == relocatedDigest)
    }

    @Test("tampered stage output is rejected before domain import")
    func tamperedArtifactIsRejected() async throws {
        let expected = Data("expected-layout".utf8)
        let tampered = Array(Data("tampered-layout".utf8))
        let binding = try fixtureArtifactBinding(
            artifactID: "layout-output",
            path: "runs/layout.oas",
            kind: .layout,
            format: .oasis,
            sha256: fixtureSHA256(data: expected),
            byteCount: UInt64(tampered.count),
            role: .output
        )
        let support = XcircuiteStageImportPlanningSupport(
            inputReader: StageImportFixedReader(bytes: tampered)
        )

        do {
            _ = try await support.loadVerified(
                binding,
                maximumByteCount: 1_024
            )
            Issue.record("Tampered stage output must not reach domain import.")
        } catch let error {
            #expect(error == .artifactIdentityMismatch(logicalID: "layout-output"))
        }
    }

    @Test("source facet root must match the exact base snapshot")
    func sourceFacetRootMismatchIsRejected() async throws {
        let facetID = try DesignFacetID(rawValue: "pdk.process")
        let actualRoot = try stageImportDigest("actual-root")
        let expectedRoot = try stageImportDigest("expected-root")
        let snapshot = try StageImportSnapshot(
            facetRoots: [
                DesignFacetRoot(facetID: facetID, digest: actualRoot),
            ]
        )
        let support = XcircuiteStageImportPlanningSupport(
            inputReader: StageImportFixedReader(bytes: [])
        )

        #expect(throws: XcircuiteStageImportPlanningError.self) {
            try support.requireFacetRoot(
                facetID,
                expectedRoot: expectedRoot,
                snapshot: DesignReadSnapshotView(snapshot)
            )
        }
        #expect(await snapshot.close() == .closed)
    }

    @Test("production layout import planner compiles verified stage output")
    func productionLayoutImportPlannerCompilesVerifiedOutput() async throws {
        let fixture = try LayoutStageImportPlannerFixture()
        let planner = XcircuiteLayoutDesignImportPlanner(
            inputReader: StageImportMappingReader(bytesByReference: fixture.bytesByReference)
        )

        let plan = try await planner.compileImportMutationPlan(
            stageResult: fixture.stageResult,
            request: fixture.request,
            baseSnapshot: DesignReadSnapshotView(fixture.snapshot)
        )

        #expect(plan.databaseID == fixture.snapshot.revision.databaseID)
        #expect(plan.baseRevision == fixture.snapshot.revision)
        #expect(plan.designSchemaBundleDigest == fixture.snapshot.designSchemaBundleDigest)
        #expect(plan.dependencyRootDigest == fixture.snapshot.dependencyRootDigest)
        #expect(
            plan.semanticDependencyGraphDigest
                == fixture.snapshot.semanticDependencyGraphDigest
        )
        let expectedEvidenceDigest = try XcircuiteStageImportEvidenceDigest.digest(
            for: fixture.stageResult
        )
        #expect(plan.sourceEvidenceDigest == expectedEvidenceDigest)
        let segment = try #require(plan.segments.first)
        #expect(plan.segments.count == 1)
        #expect(segment.targetFacet.rawValue == "layout.physical")
        #expect(await fixture.snapshot.close() == .closed)
    }

    @Test("production layout import planner rejects a stale PDK facet root")
    func productionLayoutImportPlannerRejectsStalePDKRoot() async throws {
        let staleRoot = try stageImportDigest("stale-pdk-root")
        let fixture = try LayoutStageImportPlannerFixture(
            sourcePDKRootOverride: staleRoot
        )
        let planner = XcircuiteLayoutDesignImportPlanner(
            inputReader: StageImportMappingReader(bytesByReference: fixture.bytesByReference)
        )
        let facetID = try PDKDatabaseFacet.process.designFacetID
        let actualRoot = try #require(
            fixture.snapshot.facetRoots.first(where: { $0.facetID == facetID })
        ).digest

        do {
            _ = try await planner.compileImportMutationPlan(
                stageResult: fixture.stageResult,
                request: fixture.request,
                baseSnapshot: DesignReadSnapshotView(fixture.snapshot)
            )
            Issue.record("A stale PDK source root must not produce a mutation plan.")
        } catch let error as XcircuiteStageImportPlanningError {
            #expect(
                error == .facetRootMismatch(
                    facetID: facetID,
                    expected: staleRoot,
                    actual: actualRoot
                )
            )
        }
        #expect(await fixture.snapshot.close() == .closed)
    }

    @Test("production DFT import planner compiles a completed scan result")
    func productionDFTImportPlannerCompilesCompletedResult() async throws {
        let fixture = try DFTStageImportPlannerFixture()
        let planner = XcircuiteDFTDesignImportPlanner(
            inputReader: StageImportMappingReader(bytesByReference: fixture.bytesByReference)
        )

        let plan = try await planner.compileImportMutationPlan(
            stageResult: fixture.stageResult,
            request: fixture.request,
            baseSnapshot: DesignReadSnapshotView(fixture.snapshot)
        )

        #expect(plan.databaseID == fixture.snapshot.revision.databaseID)
        #expect(plan.baseRevision == fixture.snapshot.revision)
        #expect(plan.designSchemaBundleDigest == fixture.snapshot.designSchemaBundleDigest)
        #expect(plan.dependencyRootDigest == fixture.snapshot.dependencyRootDigest)
        #expect(
            plan.semanticDependencyGraphDigest
                == fixture.snapshot.semanticDependencyGraphDigest
        )
        let expectedEvidenceDigest = try XcircuiteStageImportEvidenceDigest.digest(
            for: fixture.stageResult
        )
        #expect(plan.sourceEvidenceDigest == expectedEvidenceDigest)
        let segment = try #require(plan.segments.first)
        #expect(plan.segments.count == 1)
        #expect(segment.targetFacet.rawValue == "dft.design")
        #expect(await fixture.snapshot.close() == .closed)
    }

    @Test("production DFT import planner rejects a stale logic facet root")
    func productionDFTImportPlannerRejectsStaleLogicRoot() async throws {
        let staleRoot = try stageImportDigest("stale-logic-root")
        let fixture = try DFTStageImportPlannerFixture(
            sourceLogicRootOverride: staleRoot
        )
        let planner = XcircuiteDFTDesignImportPlanner(
            inputReader: StageImportMappingReader(bytesByReference: fixture.bytesByReference)
        )
        let facetID = try LogicDatabaseFacet.gate.designFacetID
        let actualRoot = try #require(
            fixture.snapshot.facetRoots.first(where: { $0.facetID == facetID })
        ).digest

        do {
            _ = try await planner.compileImportMutationPlan(
                stageResult: fixture.stageResult,
                request: fixture.request,
                baseSnapshot: DesignReadSnapshotView(fixture.snapshot)
            )
            Issue.record("A stale logic source root must not produce a mutation plan.")
        } catch let error as XcircuiteStageImportPlanningError {
            #expect(
                error == .facetRootMismatch(
                    facetID: facetID,
                    expected: staleRoot,
                    actual: actualRoot
                )
            )
        }
        #expect(await fixture.snapshot.close() == .closed)
    }
}

private struct StageImportFixedReader: XcircuiteMutationInputReading {
    let bytes: [UInt8]

    func readMutationInput(
        _ binding: FlowArtifactBinding,
        maximumByteCount: UInt64
    ) async throws -> [UInt8] {
        _ = binding
        guard UInt64(bytes.count) <= maximumByteCount else {
            throw StageImportTestError.budgetExceeded
        }
        return bytes
    }
}

private struct StageImportMappingReader: XcircuiteMutationInputReading {
    let bytesByReference: [ArtifactReference: [UInt8]]

    func readMutationInput(
        _ binding: FlowArtifactBinding,
        maximumByteCount: UInt64
    ) async throws -> [UInt8] {
        guard let bytes = bytesByReference[binding.reference] else {
            throw StageImportTestError.artifactUnavailable
        }
        guard UInt64(bytes.count) <= maximumByteCount else {
            throw StageImportTestError.budgetExceeded
        }
        return bytes
    }
}

private enum StageImportTestError: Error {
    case artifactUnavailable
    case budgetExceeded
    case invalidFixtureIdentity
}

private struct LayoutStageImportPlannerFixture {
    let snapshot: StageImportSnapshot
    let stageResult: FlowStageResult
    let request: XcircuiteMutationPlanCompilationRequest
    let bytesByReference: [ArtifactReference: [UInt8]]

    init(sourcePDKRootOverride: ContentDigest? = nil) throws {
        let technologyBytes = Data("VERSION 5.8 ; LAYER M1 TYPE ROUTING ; DIRECTION HORIZONTAL ; WIDTH 0.1 ; SPACING 0.1 ; END M1 END LIBRARY".utf8)
        let technologyArtifact = try fixtureArtifactReference(
            path: "inputs/technology.lef",
            kind: ArtifactKind(rawValue: "pdk.technology"),
            format: .lef,
            sha256: fixtureSHA256(data: technologyBytes),
            byteCount: UInt64(technologyBytes.count)
        )
        let manifest = PDKManifest(
            processID: "layout-import-process",
            version: "1.0.0",
            assets: [
                PDKAssetReference(assetID: "technology", role: .lef,
                    path: "technology.lef", kind: .technology, format: .lef,
                    sha256: technologyArtifact.digest.hexadecimalValue,
                    byteCount: Int64(technologyBytes.count)),
            ],
            layers: [
                PDKLayerDefinition(
                    layerID: "metal1",
                    name: "M1",
                    number: 10,
                    purpose: .metal,
                    isRoutingLayer: true,
                    aliases: ["MET1"]
                ),
            ],
            devices: [
                PDKDeviceDefinition(deviceID: "interconnect", modelName: "interconnect",
                    terminals: [PDKDeviceTerminal(name: "P", role: .input, order: 0)]),
            ],
            corners: [
                PDKCornerDefinition(cornerID: "tt", pvt: PDKPVTCondition(
                    process: PDKProcessCorner(name: "tt", nominal: true),
                    voltage: 1.8, temperatureCelsius: 25)),
            ],
            crossViewMappings: [
                PDKCrossViewMapping(mappingID: "technology", view: .lef,
                    assetID: "technology", layerIDs: ["metal1"]),
            ]
        )
        let manifestBytes = try PDKManifestCodec.encode(manifest)
        let manifestArtifact = try fixtureArtifactReference(
            path: "inputs/pdk-manifest.json",
            kind: ArtifactKind(rawValue: "pdk.technology"),
            format: .json,
            sha256: fixtureSHA256(data: manifestBytes),
            byteCount: UInt64(manifestBytes.count)
        )
        let pdk = try PDKDatabaseProcessState(
            manifest: manifest,
            manifestArtifact: manifestArtifact,
            assetArtifacts: ["technology": technologyArtifact]
        )
        let pdkDocument = try PDKDatabaseCanonicalDocument(state: pdk)
        let pdkFacetID = try PDKDatabaseFacet.process.designFacetID
        let snapshot = try StageImportSnapshot(
            facetRoots: [
                DesignFacetRoot(
                    facetID: pdkFacetID,
                    digest: pdkDocument.facetRootDigest
                ),
            ]
        )
        self.snapshot = snapshot
        let sourcePDK = try PDKDatabaseFacetSourceBinding(
            sourceRevision: snapshot.revision,
            sourceRootDigest: sourcePDKRootOverride ?? pdkDocument.facetRootDigest
        )

        guard let cellID = UUID(
            uuidString: "00000000-0000-0000-0000-000000000101"
        ), let netID = UUID(
            uuidString: "00000000-0000-0000-0000-000000000102"
        ), let shapeID = UUID(
            uuidString: "00000000-0000-0000-0000-000000000103"
        ) else {
            throw StageImportTestError.invalidFixtureIdentity
        }
        let document = LayoutDocument(
            name: "layout-import-fixture",
            cells: [
                LayoutCell(
                    id: cellID,
                    name: "top",
                    shapes: [
                        LayoutShape(
                            id: shapeID,
                            layer: LayoutLayerID(name: "M1", purpose: "drawing"),
                            netID: netID,
                            geometry: .rect(
                                LayoutRect(
                                    origin: .zero,
                                    size: LayoutSize(width: 1, height: 1)
                                )
                            )
                        ),
                    ],
                    nets: [LayoutNet(id: netID, name: "vdd")]
                ),
            ],
            topCellID: cellID
        )
        let documentBytes = try LayoutDocumentSerializer().encodeDocument(document)
        let sourceBytes = Data("layout-source-oasis".utf8)
        let documentRole = try ArtifactRole(
            validatingRawValue: "output-layout-document"
        )
        let documentBinding = try fixtureArtifactBinding(
            artifactID: "layout-document",
            path: "stages/layout-command/layout-document.json",
            kind: .layout,
            format: .json,
            sha256: fixtureSHA256(data: documentBytes),
            byteCount: UInt64(documentBytes.count),
            role: documentRole
        )
        let sourceBinding = try fixtureArtifactBinding(
            artifactID: "layout-source",
            path: "stages/layout-command/layout.oas",
            kind: .layout,
            format: .oasis,
            sha256: fixtureSHA256(data: sourceBytes),
            byteCount: UInt64(sourceBytes.count),
            role: .output
        )
        let context = XcircuiteLayoutStageImportContext(
            pdk: pdk,
            sourcePDK: sourcePDK,
            sourceArtifactLogicalID: sourceBinding.logicalID,
            metadata: ["fixture": "production-layout-import-planner"]
        )
        let contextEncoder = JSONEncoder()
        contextEncoder.outputFormatting = [.sortedKeys]
        let contextBytes = try contextEncoder.encode(context)
        let contextBinding = try fixtureArtifactBinding(
            artifactID: "layout-import-context",
            path: "inputs/layout-import-context.json",
            kind: .report,
            format: .json,
            sha256: fixtureSHA256(data: contextBytes),
            byteCount: UInt64(contextBytes.count)
        )
        let stageResult = FlowStageResult(
            stageID: "layout.command",
            status: .succeeded,
            artifacts: [documentBinding, sourceBinding]
        )
        self.stageResult = stageResult
        request = XcircuiteMutationPlanCompilationRequest(
            editScope: try XcircuiteDesignEditScope(
                targetMountID: XcircuiteDatabaseMountID(rawValue: "layout-design"),
                databaseID: snapshot.revision.databaseID,
                baseRevision: snapshot.revision,
                dependencyRootDigest: snapshot.dependencyRootDigest,
                semanticGraphDigest: snapshot.semanticDependencyGraphDigest,
                resolutionEvidenceDigest: try stageImportDigest(
                    "layout-resolution-evidence"
                ),
                operationID: DesignDatabaseOperationID(
                    rawValue: "layout-stage-import"
                ),
                budget: XcircuiteDesignEditBudget(
                    maximumPayloadByteCount: 1_048_576,
                    maximumPrimitiveMutationCount: 64,
                    maximumValidationWorkUnitCount: 4_096
                )
            ),
            sourceReferences: [
                XcircuitePlanningReference(
                    refID: "layout-import-context",
                    kind: XcircuiteLayoutDesignImportPlanner.inputSchemaID,
                    artifactID: contextBinding.reference.id.description
                ),
            ],
            mutationInputArtifact: contextBinding,
            designSchemaBundleDigest: snapshot.designSchemaBundleDigest,
            parameterHints: [:]
        )
        bytesByReference = [
            contextBinding.reference: Array(contextBytes),
            documentBinding.reference: Array(documentBytes),
            sourceBinding.reference: Array(sourceBytes),
        ]
    }
}

private struct DFTStageImportPlannerFixture {
    let snapshot: StageImportSnapshot
    let stageResult: FlowStageResult
    let request: XcircuiteMutationPlanCompilationRequest
    let bytesByReference: [ArtifactReference: [UInt8]]

    init(sourceLogicRootOverride: ContentDigest? = nil) throws {
        let logicRoot = try stageImportDigest("dft-logic-root")
        let libraryRoot = try stageImportDigest("dft-library-root")
        let logicFacetID = try LogicDatabaseFacet.gate.designFacetID
        let libraryFacetID = try StandardCellLibraryDatabaseFacet.library.designFacetID
        let snapshot = try StageImportSnapshot(
            facetRoots: [
                DesignFacetRoot(facetID: logicFacetID, digest: logicRoot),
                DesignFacetRoot(facetID: libraryFacetID, digest: libraryRoot),
            ]
        )
        self.snapshot = snapshot
        let sourceLogic = LogicDatabaseExactFacetBinding(
            sourceRevision: snapshot.revision,
            sourceFacet: .gate,
            sourceRootDigest: sourceLogicRootOverride ?? logicRoot
        )
        let sourceLibrary = try StandardCellLibraryFacetSourceBinding(
            sourceRevision: snapshot.revision,
            sourceRootDigest: libraryRoot
        )
        let scanArchitecture = DFTScanArchitecture(
            name: "top-scan",
            clocks: [
                DFTScanClock(
                    id: "scan-clock",
                    signalName: "scan_clk",
                    periodNanoseconds: 10
                ),
            ],
            domains: [
                DFTScanDomain(
                    id: "scan-domain",
                    clockID: "scan-clock",
                    chainCount: 1,
                    estimatedElementCount: 4
                ),
            ],
            scanEnableSignal: "scan_enable",
            testModeSignal: "test_mode"
        )
        let scanPlan = DFTScanPlan(
            architecture: scanArchitecture,
            chains: [
                DFTScanChain(
                    id: "scan-chain",
                    domainID: "scan-domain",
                    index: 0,
                    estimatedElementCount: 4,
                    scanInSignal: "scan_in",
                    scanOutSignal: "scan_out"
                ),
            ],
            totalEstimatedElementCount: 4,
            maximumEstimatedChainLength: 4
        )
        let result = try DFTResult(
            schemaVersion: 1,
            runID: "dft-stage-import",
            status: .completed,
            provenance: DFTExecutionSupport.provenance(
                engineID: "dft.scan-insertion",
                implementationID: "production-dft-import-planner-fixture",
                implementationVersion: "1.0.0",
                startedAt: Date(timeIntervalSince1970: 0),
                completedAt: Date(timeIntervalSince1970: 1),
                seed: 1
            ),
            payload: DFTPayload(
                transformedDesign: nil,
                faultCoverage: nil,
                scanPlan: scanPlan
            )
        )
        let sourceBytes = Data("dft-source-constraints".utf8)
        let resultEncoder = JSONEncoder()
        resultEncoder.dateEncodingStrategy = .iso8601
        resultEncoder.outputFormatting = [.sortedKeys]
        let resultBytes = try resultEncoder.encode(result)
        let sourceBinding = try fixtureArtifactBinding(
            artifactID: "dft-source",
            path: "stages/dft-scan/source.json",
            kind: .constraints,
            format: .json,
            sha256: fixtureSHA256(data: sourceBytes),
            byteCount: UInt64(sourceBytes.count),
            role: .input
        )
        let resultBinding = try fixtureArtifactBinding(
            artifactID: "dft-result",
            path: "stages/dft-scan/result.json",
            kind: .report,
            format: .json,
            sha256: fixtureSHA256(data: resultBytes),
            byteCount: UInt64(resultBytes.count),
            role: .output
        )
        let context = XcircuiteDFTStageImportContext(
            sourceLogic: sourceLogic,
            sourceLibrary: sourceLibrary,
            sourceArtifactLogicalID: sourceBinding.logicalID,
            metadata: ["fixture": "production-dft-import-planner"]
        )
        let contextEncoder = JSONEncoder()
        contextEncoder.outputFormatting = [.sortedKeys]
        let contextBytes = try contextEncoder.encode(context)
        let contextBinding = try fixtureArtifactBinding(
            artifactID: "dft-import-context",
            path: "inputs/dft-import-context.json",
            kind: .report,
            format: .json,
            sha256: fixtureSHA256(data: contextBytes),
            byteCount: UInt64(contextBytes.count)
        )
        let stageResult = FlowStageResult(
            stageID: "dft.scan-insertion",
            status: .succeeded,
            artifacts: [sourceBinding, resultBinding]
        )
        self.stageResult = stageResult
        request = XcircuiteMutationPlanCompilationRequest(
            editScope: try XcircuiteDesignEditScope(
                targetMountID: XcircuiteDatabaseMountID(rawValue: "dft-design"),
                databaseID: snapshot.revision.databaseID,
                baseRevision: snapshot.revision,
                dependencyRootDigest: snapshot.dependencyRootDigest,
                semanticGraphDigest: snapshot.semanticDependencyGraphDigest,
                resolutionEvidenceDigest: try stageImportDigest(
                    "dft-resolution-evidence"
                ),
                operationID: DesignDatabaseOperationID(
                    rawValue: "dft-stage-import"
                ),
                budget: XcircuiteDesignEditBudget(
                    maximumPayloadByteCount: 1_048_576,
                    maximumPrimitiveMutationCount: 64,
                    maximumValidationWorkUnitCount: 4_096
                )
            ),
            sourceReferences: [
                XcircuitePlanningReference(
                    refID: "dft-import-context",
                    kind: XcircuiteDFTDesignImportPlanner.inputSchemaID,
                    artifactID: contextBinding.reference.id.description
                ),
            ],
            mutationInputArtifact: contextBinding,
            designSchemaBundleDigest: snapshot.designSchemaBundleDigest,
            parameterHints: [:]
        )
        bytesByReference = [
            contextBinding.reference: Array(contextBytes),
            sourceBinding.reference: Array(sourceBytes),
            resultBinding.reference: Array(resultBytes),
        ]
    }
}

actor StageImportSnapshot: DesignReadSnapshot {
    nonisolated let revision: DesignRevisionReference
    nonisolated let parents: [DesignRevisionReference] = []
    nonisolated let stateDigest: ContentDigest
    nonisolated let designSchemaBundle: DesignSchemaBundle
    nonisolated let designSchemaBundleDigest: ContentDigest
    nonisolated let directDependencyLock: DesignDependencyLock
    nonisolated let dependencyRootDigest: ContentDigest
    nonisolated let semanticDependencyGraphDigest: ContentDigest
    nonisolated let facetRoots: [DesignFacetRoot]
    nonisolated let directChangeRootDigest: ContentDigest
    nonisolated let projectionSemantics: [DesignProjectionSemanticDescriptor] = []
    nonisolated let materializationBindings: DesignProjectionMaterializationBindingSet

    private var isClosed = false

    init(facetRoots: [DesignFacetRoot]) throws {
        let databaseID = try DesignDatabaseID(high: 71, low: 72)
        revision = DesignRevisionReference(
            databaseID: databaseID,
            revisionID: DesignRevisionID(high: 73, low: 74)
        )
        let identityDigest = try stageImportDigest("snapshot-identity")
        stateDigest = identityDigest
        designSchemaBundle = try DesignSchemaBundle(
            members: [],
            rootDigest: identityDigest
        )
        designSchemaBundleDigest = identityDigest
        directDependencyLock = try DesignDependencyLock(entries: [])
        dependencyRootDigest = try stageImportDigest("dependency-root")
        semanticDependencyGraphDigest = try stageImportDigest("semantic-graph")
        self.facetRoots = facetRoots
        directChangeRootDigest = identityDigest
        materializationBindings = try DesignProjectionMaterializationBindingSet([])
    }

    func query(
        _ request: DesignQueryRequest
    ) async throws(DesignDatabaseError) -> DesignQueryPage {
        guard !isClosed else { throw .closed }
        throw .projectionUnavailable(request.family)
    }

    func close() async -> DesignSnapshotTermination {
        guard !isClosed else { return .alreadyClosed }
        isClosed = true
        return .closed
    }
}

private func stageImportDigest(_ value: String) throws -> ContentDigest {
    try SHA256ContentDigester().digest(data: Data(value.utf8))
}
