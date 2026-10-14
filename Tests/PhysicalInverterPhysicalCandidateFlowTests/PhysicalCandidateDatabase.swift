import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignDatabaseRuntime
import DesignFlowKernel
import Foundation
import LogicDesignDatabaseSchema
import LogicIR
import LogicDesignSerialization
import PDKCore
import PDKDesignDatabaseSchema
import PDKStandardViews
import PhysicalDesignDatabaseRuntimeAdapter
import PhysicalDesignDatabaseSchema
import PhysicalInverterCharacterizationSupport
import StandardCellLibraryDesignDatabaseSchema
import Testing
import Xcircuite
import XcircuiteDatabaseProviders

struct PhysicalCandidateDatabase: Sendable {
    let fixture: PhysicalCandidateFixture
    let provider: DesignDatabaseRuntimeProvider
    let handle: any DesignDatabaseHandle
    let registration: DesignDatabaseRuntimeRegistrationBundle
    let locator: DesignDatabaseLocator
    let scope: DesignAuthorizationSubjectScopeID

    struct Candidate: Sendable {
        let plan: XcircuiteCandidatePlan
        let planArtifact: FlowArtifactBinding
        let execution: XcircuiteCandidateMutationExecution
        let artifacts: XcircuiteCandidateMutationExecutionArtifacts
        let revision: DesignRevisionReference
        let state: PhysicalDatabaseState
    }

    private struct Intent: Encodable {
        let runID: String
        let base: DesignRevisionReference
        let sourceRunID: String
        let sourceDEF: ArtifactReference
        let originalMasterDigests: [String: String]
    }

    static func create(fixture: PhysicalCandidateFixture) async throws -> Self {
        let registration = try XcircuiteDesignDatabaseRegistrationBuilder().build()
        let locator = try DesignDatabaseLocator(namespace: "same-inverter", segments: ["working-design"])
        let scope = try DesignAuthorizationSubjectScopeID(high: 724, low: 1)
        let genesis = try DesignDatabaseRuntimeGenesisRequest(locator: locator, databaseID: DesignDatabaseID(high: 724, low: 2),
            genesisRevisionID: DesignRevisionID(high: 724, low: 3), authorizationSubjectScopeID: scope,
            operationID: DesignDatabaseOperationID(rawValue: "create-same-inverter"), declaredFeatureCapabilities: DesignCapabilitySet([]),
            initialSchemaBundle: registration.designSchemaBundle, registrationDigest: registration.registrationDigest)
        let provider = DesignDatabaseRuntimeProvider(registration: registration,
            containerProvider: try XcircuiteManagedLocalSQLiteContainerProvider(rootDirectory: fixture.root.appending(path: "databases")),
            authorizationSubjectScopeID: scope, creationRequestedAuthorization: DesignDatabaseAuthorizationGrantSet([
                .read, .proposeCandidate, .promoteReference, .retain, .inspectOwnOperationOutcome]), authorizer: FixtureAuthorizer())
        let handle = try await provider.create(.init(locator: locator, databaseID: genesis.databaseID,
            genesisRevisionID: genesis.genesisRevisionID, operationID: genesis.operationID,
            initialSchemaBundle: registration.designSchemaBundle, declaredFeatureCapabilities: genesis.declaredFeatureCapabilities,
            requestDigest: genesis.requestDigest))
        return Self(fixture: fixture, provider: provider, handle: handle, registration: registration, locator: locator, scope: scope)
    }

    func seed() async throws -> (revision: DesignRevisionReference, generation: UInt64) {
        let manifest = fixture.timing.manifest
        var identities: [String: ArtifactReference] = [:]
        for asset in manifest.assets {
            let binding = try await fixture.store.makeArtifactBinding(forProjectRelativePath: asset.path,
                logicalID: "pdk-" + asset.assetID, role: .input,
                kind: ArtifactKind(rawValue: "pdk." + asset.kind.rawValue.lowercased()), format: asset.format)
            identities[asset.assetID] = binding.reference
        }
        let pdkArtifact = try ArtifactReference(id: fixture.timing.pdk.reference.id,
            descriptor: .init(role: .input, kind: ArtifactKind(rawValue: "pdk.technology"), format: .json))
        let pdk = try PDKDatabaseProcessState(manifest: manifest, manifestArtifact: pdkArtifact, assetArtifacts: identities)
        var base = handle.genesisRevision
        var generation: UInt64 = 1
        var snapshot = try await handle.openSnapshot(at: base)
        do {
            let plan = try PDKDatabaseMutationPlanCompiler().compile(pdk, segmentID: DesignMutationPlanSegmentID(rawValue: "seed-pdk"),
                databaseID: handle.databaseID, baseRevision: base, designSchemaBundleDigest: snapshot.designSchemaBundleDigest,
                dependencyRootDigest: snapshot.dependencyRootDigest, semanticDependencyGraphDigest: snapshot.semanticDependencyGraphDigest,
                sourceEvidenceDigest: fixture.timing.pdk.reference.digest)
            try #require(await snapshot.close() == .closed)
            base = try await submitAndPromote(plan, name: "seed-pdk", generation: generation)
        } catch { _ = await snapshot.close(); throw error }
        generation += 1
        snapshot = try await handle.openSnapshot(at: base)
        do {
            let pdkFacet = try PDKDatabaseFacet.process.designFacetID
            let pdkRoot = try #require(snapshot.facetRoots.first { $0.facetID == pdkFacet }?.digest)
            let sourcePDK = try PDKDatabaseFacetSourceBinding(sourceRevision: base, sourceRootDigest: pdkRoot)
            var views: [StandardCellLibraryView] = []
            let formats: [(String, PDKStandardViewFormat)] = [("cells", .lef), ("mask", .gdsii), ("spice", .spice), ("liberty", .liberty)]
            for (id, format) in formats {
                let asset = try #require(manifest.assets.first { $0.assetID == id })
                let canonicalAsset = try #require(identities[id])
                let locator = try ArtifactLocator(location: .init(workspaceRelativePath: asset.path), role: .input,
                    kind: canonicalAsset.descriptor.kind, format: format.fileFormat)
                let inspection = try await LocalPDKStandardViewInspector().execute(.init(runID: "inspect-" + id,
                    inputs: [locator], format: format, assetID: id, projectRootPath: fixture.root.path))
                try #require(inspection.payload.isValid, "Actual standard view inspection failed: \(inspection.payload.findings)")
                let inspected = try #require(inspection.payload.inspection)
                #expect(inspected.sourceArtifact == canonicalAsset)
                #expect(inspected.cellNames == ["INV"])
                if id == "cells" {
                    #expect(inspected.layerNames == ["M1"])
                    let document = try #require(inspected.lefDocument)
                    #expect(document.sites.count == 1)
                    let site = try #require(document.sites.first { $0.name == "core" })
                    #expect(site.width == 0.1 && site.height == fixture.master.size.height)
                    let macro = try #require(document.macros.first { $0.name == "INV" })
                    #expect(Set(macro.pins.map(\.name)) == Set(PhysicalCandidateFixture.ports))
                    for pin in macro.pins {
                        #expect(!pin.ports.isEmpty)
                        #expect(pin.ports.allSatisfy { $0.layerName == "M1" && !$0.rects.isEmpty })
                    }
                }
                views.append(try StandardCellLibraryView(assetID: id, inspection: inspected))
            }
            let library = try StandardCellLibraryState(libraryID: "sample-inverter-library", pdk: pdk, sourcePDK: sourcePDK, views: views)
            let plan = try StandardCellLibraryMutationPlanCompiler().compile(library,
                segmentID: DesignMutationPlanSegmentID(rawValue: "seed-library"), databaseID: handle.databaseID, baseRevision: base,
                designSchemaBundleDigest: snapshot.designSchemaBundleDigest, dependencyRootDigest: snapshot.dependencyRootDigest,
                semanticDependencyGraphDigest: snapshot.semanticDependencyGraphDigest, sourceEvidenceDigest: fixture.timing.library.reference.digest)
            try #require(await snapshot.close() == .closed)
            base = try await submitAndPromote(plan, name: "seed-library", generation: generation)
        } catch { _ = await snapshot.close(); throw error }
        generation += 1
        snapshot = try await handle.openSnapshot(at: base)
        do {
            let ports: [RTLPort] = PhysicalCandidateFixture.ports.map { name in
                .init(id: "port-" + name, name: name, direction: name == "in" ? .input : name == "out" ? .output : .inOut)
            }
            let rtl = RTLDesign(topModuleName: "TOP", modules: [RTLModule(id: "rtl-TOP", name: "TOP", ports: ports)])
            let plan = try await LogicDatabaseMutationPlanCompiler().compile(.rtl(rtl),
                segmentID: DesignMutationPlanSegmentID(rawValue: "seed-rtl"), baseSnapshot: snapshot,
                sourceEvidenceDigest: fixture.timing.design.reference.digest)
            try #require(await snapshot.close() == .closed)
            base = try await submitAndPromote(plan, name: "seed-rtl", generation: generation)
        } catch { _ = await snapshot.close(); throw error }
        generation += 1
        snapshot = try await handle.openSnapshot(at: base)
        do {
            let rtlFacet = try LogicDatabaseFacet.rtl.designFacetID
            let rtlRoot = try #require(snapshot.facetRoots.first { $0.facetID == rtlFacet }?.digest)
            let ports: [RTLPort] = PhysicalCandidateFixture.ports.map { name in
                .init(id: "port-" + name, name: name, direction: name == "in" ? .input : name == "out" ? .output : .inOut)
            }
            let pins: [GatePin] = PhysicalCandidateFixture.ports.map { name in
                .init(id: "U1/" + name, name: name, direction: name == "in" ? .input : name == "out" ? .output : .inOut, netID: name)
            }
            let nets: [GateNet] = PhysicalCandidateFixture.ports.map { name in
                .init(id: name, name: name, driverPinIDs: name == "out" ? ["U1/out"] : [], loadPinIDs: name == "in" ? ["U1/in"] : [])
            }
            let gate = GateDesign(topModuleName: "TOP", modules: [GateModule(id: "gate-TOP", name: "TOP", ports: ports,
                portBindings: ports.map { .init(portID: $0.id, netID: $0.name) },
                cells: [.init(id: "U1", type: "INV", instanceName: "U1", pins: pins)], nets: nets)])
            let plan = try await LogicDatabaseMutationPlanCompiler().compile(.gate(gate,
                sourceRTL: .init(sourceRevision: base, sourceFacet: .rtl, sourceRootDigest: rtlRoot)),
                segmentID: DesignMutationPlanSegmentID(rawValue: "seed-gate"), baseSnapshot: snapshot,
                sourceEvidenceDigest: fixture.timing.design.reference.digest)
            try #require(await snapshot.close() == .closed)
            base = try await submitAndPromote(plan, name: "seed-gate", generation: generation)
        } catch { _ = await snapshot.close(); throw error }
        return (base, generation + 1)
    }

    func importCandidate(_ produced: PhysicalCandidateFixture.Produced, base: DesignRevisionReference,
        name: String, registry: XcircuiteOperationRegistry) async throws -> Candidate {
        let snapshot = try await handle.openSnapshot(at: base)
        let scope: XcircuiteDesignEditScope
        let context: XcircuitePhysicalStageImportContext
        do {
            let logicFacet = try LogicDatabaseFacet.gate.designFacetID
            let pdkFacet = try PDKDatabaseFacet.process.designFacetID
            let libraryFacet = try StandardCellLibraryDatabaseFacet.library.designFacetID
            func root(_ facet: DesignFacetID) throws -> ContentDigest { try #require(snapshot.facetRoots.first { $0.facetID == facet }?.digest) }
            scope = try XcircuiteDesignEditScope(targetMountID: XcircuiteDatabaseMountID(rawValue: "physical"),
                databaseID: handle.databaseID, baseRevision: base, dependencyRootDigest: snapshot.dependencyRootDigest,
                semanticGraphDigest: snapshot.semanticDependencyGraphDigest,
                resolutionEvidenceDigest: SHA256ContentDigester().digest(data: Data("local-same-inverter-resolution".utf8)),
                operationID: DesignDatabaseOperationID(rawValue: "commit-" + name),
                budget: .init(maximumPayloadByteCount: 16 * 1_024 * 1_024, maximumPrimitiveMutationCount: 4096, maximumValidationWorkUnitCount: 65_536))
            context = try .init(sourceLogic: .init(sourceRevision: base, sourceFacet: .gate, sourceRootDigest: root(logicFacet)),
                sourcePDK: .init(sourceRevision: base, sourceRootDigest: root(pdkFacet)),
                sourceLibrary: .init(sourceRevision: base, sourceRootDigest: root(libraryFacet)),
                resultLogicalID: produced.domainResult.logicalID, requestLogicalID: produced.request.logicalID,
                snapshotLogicalID: produced.snapshotBinding.logicalID, defLogicalID: produced.def.logicalID,
                manifestLogicalID: produced.manifest.logicalID, maximumSourceByteCount: 4 * 1_024 * 1_024,
                maximumGeometryRecordCount: 4096, maximumDEFByteCount: 1_048_576)
            try #require(await snapshot.close() == .closed)
        } catch { _ = await snapshot.close(); throw error }
        let runID = "candidate-" + name
        let now = Date()
        let manifest = try FlowRunManifest(runID: runID, status: .created,
            actor: .init(kind: .agent, identifier: "same-inverter-agent"), createdAt: now, updatedAt: now)
        _ = try await fixture.store.createRunLedger(.init(runID: runID, runManifest: manifest, stages: []))
        let input = try await fixture.store.persistProjectArtifact(content: PhysicalInverterCharacterizationFixture.encode(context),
            logicalID: name + "-import-context", relativePath: ArtifactRelativePath(segments: [name + "-import-context.json"]),
            descriptor: .init(role: .input, kind: .request, format: .json), mode: .immutable)
        let problem = try await fixture.store.persistProjectArtifact(content: PhysicalInverterCharacterizationFixture.encode(
            Intent(runID: runID, base: base, sourceRunID: produced.runID, sourceDEF: produced.def.reference, originalMasterDigests: fixture.master.contentDigests)),
            logicalID: name + "-repair-intent", relativePath: ArtifactRelativePath(segments: [name + "-repair-intent.json"]),
            descriptor: .init(role: .input, kind: .request, format: .json), mode: .immutable)
        let source = XcircuitePlanningReference(refID: name + "-repair-intent", kind: "physical-candidate-repair-intent", path: problem.path, artifactID: problem.reference.id.description)
        let registration = try #require(registry.stageThenImportRegistrations.first { $0.spec.stageID == "physical.global-route" })
        let plan = XcircuiteCandidatePlan(planID: name + "-plan", problemID: name + "-repair", runID: runID,
            sourceProblemRef: source, sourceReferences: [source, .init(refID: name + "-import-context", kind: registration.inputSchemaID,
                path: input.path, artifactID: input.reference.id.description)], mutationInputArtifact: input, editScope: scope,
            operationKey: registration.registration.key, handlerVersion: registration.registration.handlerVersion,
            inputSchemaID: registration.inputSchemaID, parameterHints: [:], verificationRequirements: registration.requiredVerification)
        let planArtifact = try await XcircuiteCandidatePlanArtifactStore(workspaceStore: fixture.store, operationRegistry: registry).persist(plan)
        let execution = try await XcircuiteCandidatePlanExecutor(operationRegistry: registry).execute(plan, importing: produced.verified, using: handle)
        let artifacts = try await XcircuiteCandidateMutationExecutionStore(workspaceStore: fixture.store).persist(execution)
        guard case .committed(let receipt) = execution.commitExecution.commitResult else { throw Failure.commitRefused("Candidate import: \(execution.commitExecution.commitResult)") }
        #expect(receipt.baseRevision == base && receipt.candidateRevision != base)
        let state = try await read(receipt.candidateRevision, parent: base)
        let submitted = try PhysicalDatabaseCanonicalCodec.decode(Data(#require(execution.mutationPlan.segments.first).payload))
        #expect(state == submitted)
        #expect(state.sourceArtifact.id == produced.def.reference.id && state.sourceArtifact.descriptor.role == .input)
        #expect(state.snapshot.cells == produced.snapshot.cells.sorted { $0.id < $1.id })
        #expect(state.snapshot.routes.map(\.netID) == produced.snapshot.routes.sorted { $0.id < $1.id }.map(\.netID))
        #expect(Set(state.snapshot.nets.map(\.id)) == Set(produced.snapshot.nets.map(\.id)))
        #expect(state.snapshot.nets.allSatisfy { $0.routingClass == .special && $0.defUse == nil })
        #expect(state.snapshot.pins == produced.snapshot.pins.sorted { $0.id < $1.id })
        let mapping = try #require(state.metadata[XcircuitePhysicalDesignImportPlanner.purposeMappingMetadataKey])
        let purpose = try JSONDecoder().decode(XcircuitePhysicalPurposeBindingEvidence.self, from: Data(mapping.utf8))
        #expect(purpose.producerDEF == produced.def.reference && purpose.canonicalInputDEF == state.sourceArtifact)
        return Candidate(plan: plan, planArtifact: planArtifact, execution: execution, artifacts: artifacts,
            revision: receipt.candidateRevision, state: state)
    }

    func read(_ revision: DesignRevisionReference, parent: DesignRevisionReference? = nil) async throws -> PhysicalDatabaseState {
        let snapshot = try await handle.openSnapshot(at: revision)
        do {
            if let parent { #expect(snapshot.parents == [parent]) }
            let state = try await PhysicalDesignDatabaseSnapshotReader().readState(from: snapshot, budget: .init())
            #expect(state.invalidation == nil)
            let physical = try #require(state.physical)
            try #require(await snapshot.close() == .closed)
            return physical
        } catch { _ = await snapshot.close(); throw error }
    }

    func submitAndPromote(_ plan: DesignMutationPlan, name: String, generation: UInt64) async throws -> DesignRevisionReference {
        let operation = try DesignDatabaseOperationID(rawValue: "commit-" + name)
        let digest = try DesignMutationPlanDigest.request(operationID: operation, planDigest: plan.planDigest, using: SHA256ContentDigester())
        let submitted = try await handle.submit(.init(operationID: operation, plan: plan, requestDigest: digest))
        guard case .committed(let receipt) = submitted else { throw Failure.commitRefused("Seed \(name): \(submitted)") }
        _ = try await promoteSeed(receipt.candidateRevision, base: plan.baseRevision, generation: generation, name: name)
        return receipt.candidateRevision
    }

    func promoteSeed(_ revision: DesignRevisionReference, base: DesignRevisionReference, generation: UInt64, name: String) async throws -> UInt64 {
        let operation = try DesignDatabaseOperationID(rawValue: "promote-" + name)
        let digest = try DesignReferenceUpdateDigest.request(operationID: operation, name: .main,
            expectedGeneration: generation, expectedRevision: base, desiredRevision: revision, using: SHA256ContentDigester())
        guard case .applied(let receipt) = try await handle.compareAndSetReference(.init(operationID: operation, name: .main,
            expectedGeneration: generation, expectedRevision: base, desiredRevision: revision, requestDigest: digest)) else { throw Failure.promotionRefused }
        #expect(receipt.currentRevision == revision && receipt.generation == generation + 1)
        return receipt.generation
    }

    func retain(_ candidate: Candidate) async throws -> DesignRevisionRetentionReceipt {
        let retained = try await retainWithRequest(candidate)
        return retained.receipt
    }

    func retainWithRequest(_ candidate: Candidate) async throws
        -> (receipt: DesignRevisionRetentionReceipt, request: DesignRevisionRetentionRequest) {
        let intent = try XcircuitePhysicalCandidateRetentionIntent(targetMountID: candidate.plan.editScope.targetMountID,
            operationID: DesignDatabaseOperationID(rawValue: "retain-" + candidate.plan.runID),
            claimID: DesignRevisionRetentionID(rawValue: "claim-" + candidate.plan.runID),
            reason: DesignRevisionRetentionReason(rawValue: "human-review"), evidenceDigest: candidate.planArtifact.reference.digest)
        let outcome = await XcircuitePhysicalCandidateRetentionHook().retain(commit: candidate.execution.commitExecution,
            intent: intent, retainedPlanArtifact: candidate.planArtifact.reference, using: handle)
        try #require(outcome.isProtected, "Actual retention failed: \(outcome)")
        _ = try await XcircuitePhysicalCandidateRetentionStore(workspaceStore: fixture.store).persist(outcome,
            rawIntent: PhysicalInverterCharacterizationFixture.encode(intent), runID: candidate.plan.runID,
            candidatePlanArtifact: candidate.planArtifact, commitExecutionArtifact: candidate.artifacts.commitExecution,
            actor: .init(kind: .agent, identifier: "same-inverter-agent"))
        guard case .applied(let receipt) = try #require(outcome.execution).status else { throw Failure.retentionRefused }
        return (receipt, try #require(outcome.request))
    }

    func maintenance() async throws -> (DesignDatabaseRuntimeProvider, any DesignDatabaseHandle, any DesignDatabaseMaintenanceHandle) {
        let runtime = DesignDatabaseRuntimeProvider(registration: registration,
            containerProvider: try XcircuiteManagedLocalSQLiteMaintenanceContainerProvider(rootDirectory: fixture.root.appending(path: "databases")),
            authorizationSubjectScopeID: scope, creationRequestedAuthorization: DesignDatabaseAuthorizationGrantSet([]),
            authorizer: FixtureAuthorizer())
        let handle = try await runtime.open(.init(locator: locator, expectedDatabaseID: self.handle.databaseID,
            requiredFeatureCapabilities: DesignCapabilitySet([]), requestedAuthorization: DesignDatabaseAuthorizationGrantSet([.read, .retain, .administer, .inspectOwnOperationOutcome])))
        return (runtime, handle, try #require(handle as? any DesignDatabaseMaintenanceHandle))
    }

    enum Failure: Error { case commitRefused(String), promotionRefused, retentionRefused }

    private struct FixtureAuthorizer: DesignDatabaseAuthorizing {
        func authorizeRequestedGrants(_ requestedGrants: DesignDatabaseAuthorizationGrantSet,
            for subjectScopeID: DesignAuthorizationSubjectScopeID) async throws(DesignDatabaseError) -> DesignDatabaseAuthorizationGrantSet { requestedGrants }
        func authorize(_ grant: DesignDatabaseAuthorizationGrant,
            for subjectScopeID: DesignAuthorizationSubjectScopeID) async throws(DesignDatabaseError) {}
    }
}
