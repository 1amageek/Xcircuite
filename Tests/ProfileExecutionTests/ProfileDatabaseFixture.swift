import CircuiteFoundation
import Database
import DesignDatabaseCore
import DesignDatabaseRuntime
import DesignFlowKernel
import Foundation
import PDKDesignDatabaseRuntimeAdapter
import PDKDesignDatabaseSchema
import Testing
import XcircuiteDatabaseProviders
import XcircuiteFlowCLISupport
@testable import Xcircuite

struct ProfileDatabaseFixture {
    let fixture: ProfileFixture
    let mount: XcircuiteDesignDatabaseMount
    let genesis: DesignRevisionReference
    let host: ProfileDatabaseHost

    static func make() async throws -> Self {
        let fixture = try await ProfileFixture.make(prepareRun: false)
        let profileID = try XcircuiteDatabaseProviderProfileID(rawValue: "local-sqlite")
        let mount = try XcircuiteDesignDatabaseMount(mountID: .init(rawValue: "profile"),
            alias: .init(rawValue: "profile"), providerProfileID: profileID,
            availabilityReference: .init(namespace: "workspace", segments: ["profiles", "active"]),
            expectedDatabaseID: .init(high: 561, low: 1),
            requestedAuthorization: .init([.read, .proposeCandidate, .inspectOwnOperationOutcome]),
            requiredFeatureCapabilities: [], necessity: .required, cachePolicy: .providerOnly)
        let host = ProfileDatabaseHost(root: fixture.root, profileID: profileID)
        let runtime = try host.runtime()
        let result = try await runtime.createDatabase(.init(mount: mount,
            genesisRevisionID: .init(high: 561, low: 2), operationID: .init(rawValue: "create-profile"),
            declaredFeatureCapabilities: .init([])))
        guard case .created(let created) = result else { throw ProfileDatabaseFixtureError.creation }
        try await fixture.store.upsertDatabaseMount(mount)
        return .init(fixture: fixture, mount: mount, genesis: created.genesisRevision, host: host)
    }
    func open() async throws -> XcircuiteWorkspaceSession {
        try await host.openWorkspace(projectRoot: fixture.root, manifest: fixture.store.loadManifest())
    }
    func registrationPlan(snapshot: any DesignReadSnapshotReading,
                          reader: any XcircuiteMutationInputReading,
                          operationID: String = "retain-profile") throws -> (XcircuiteOperationRegistry, XcircuiteCandidatePlan) {
        let registry = try XcircuiteFlowRuntimeSpec(executors: []).makeOperationRegistry(mutationInputReader: reader)
        let key = XcircuiteCanonicalMutationRegistrations.operationKey(for: try PDKDatabaseProfileSchema.facetID)
        let mutation = try #require(registry.mutationRegistration(for: key))
        let url = try fixture.write(ProfileRegistrationRequest(profile: fixture.profile), name: "registration.json")
        let binding = try StageArtifactReferenceBuilder().reference(for: url, projectRoot: fixture.root,
            role: .input, kind: .report, format: .json)
        let source = XcircuitePlanningReference(refID: "registration", kind: mutation.inputSchemaID,
            path: binding.path, artifactID: binding.reference.id.description)
        let scope = try XcircuiteDesignEditScope(targetMountID: mount.mountID, databaseID: mount.expectedDatabaseID,
            baseRevision: snapshot.revision, dependencyRootDigest: snapshot.dependencyRootDigest,
            semanticGraphDigest: snapshot.semanticDependencyGraphDigest,
            resolutionEvidenceDigest: binding.reference.digest, operationID: .init(rawValue: operationID),
            budget: .init(maximumPayloadByteCount: 1048576, maximumPrimitiveMutationCount: 1024,
                          maximumValidationWorkUnitCount: 4096))
        return (registry, .init(planID: "profile-registration", problemID: "profile-input", runID: fixture.runID,
            sourceProblemRef: source, sourceReferences: [source], mutationInputArtifact: binding, editScope: scope,
            operationKey: key, handlerVersion: mutation.registration.handlerVersion, inputSchemaID: mutation.inputSchemaID,
            parameterHints: [:], verificationRequirements: mutation.requiredVerification))
    }
    func register() async throws -> ProfileExecutionProfileRequest {
        let session = try await open()
        do {
            let handle = try await session.handle(for: mount.mountID)
            let snapshot = try await handle.openSnapshot(at: genesis)
            let (_, plan) = try registrationPlan(snapshot: snapshot, reader: fixture.store)
            #expect(await snapshot.close() == .closed)
            let registry = try XcircuiteFlowRuntimeSpec(executors: []).makeOperationRegistry(mutationInputReader: fixture.store)
            let execution = try await XcircuiteCandidatePlanExecutor(operationRegistry: registry).execute(plan, using: handle)
            #expect(Set(execution.commitExecution.verificationRequirements.map(\.kind)) == [.review, .approval])
            guard case .committed(let receipt) = execution.commitExecution.commitResult else {
                throw ProfileDatabaseFixtureError.commit
            }
            #expect(try await handle.resolve(.named(.main)) == genesis)
            let candidate = try await handle.openSnapshot(at: receipt.candidateRevision)
            let retained = try #require(try await NativePDKDatabaseProfileReader().readProfile(from: candidate,
                budget: .init()))
            let scope = ProfileExecutionProfileRequest.DatabaseScope(mountID: mount.mountID,
                databaseID: mount.expectedDatabaseID, revision: candidate.revision,
                facetRootDigest: retained.facetRootDigest, dependencyLockDigest: candidate.dependencyRootDigest)
            #expect(retained.state.claim.semanticSelectionDigest == fixture.profile.expectedProfileIdentity)
            #expect(await candidate.close() == .closed)
            #expect(await session.shutdown() == .closed)
            return profile(scope)
        } catch {
            #expect(await session.shutdown() == .closed)
            throw error
        }
    }
    func profile(_ scope: ProfileExecutionProfileRequest.DatabaseScope) -> ProfileExecutionProfileRequest {
        let p = fixture.profile
        return .init(definition: p.definition, manifest: p.manifest, sources: p.sources,
            expectedProfileIdentity: p.expectedProfileIdentity, database: scope, requirementIDs: p.requirementIDs,
            cornerIDs: p.cornerIDs, inspectionPolicyIdentity: p.inspectionPolicyIdentity,
            admissionBudget: p.admissionBudget, consumptionBudget: p.consumptionBudget, accessBudget: p.accessBudget)
    }
    func request(_ profile: ProfileExecutionProfileRequest) -> ProfileSimulationRequest {
        let original = fixture.request()
        return .init(profile: profile, circuit: original.circuit, routes: original.routes, settings: original.settings)
    }
}
