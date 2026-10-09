import CircuiteFoundation
import DesignDatabaseCore
import Foundation
import PDKDesignDatabaseRuntimeAdapter
import PDKDesignDatabaseSchema
import PDKProfileAdmission
import PDKSpiceProfileInspection
import TimingCore
import TimingPDKProfileInspection

public struct ProfileCanonicalMutationCompiler: XcircuiteMutationPlanCompiling {
    private let context: XcircuiteMutationPlanCompilerFactoryContext
    private let root: URL?
    public init(context: XcircuiteMutationPlanCompilerFactoryContext) throws {
        guard context.schemaID == (try PDKDatabaseProfileSchema.schemaID), context.schemaVersion == .v1,
              context.adapterVersion == PDKDatabaseProfileSchema.adapterVersion,
              context.targetFacet == (try PDKDatabaseProfileSchema.facetID) else {
            throw ProfileExecutionError.invalidRequest("canonical profile compiler schema/facet/adapter")
        }
        self.context = context
        self.root = (context.inputReader as? any ProfileMutationSourceRootProviding)?.profileSourceRoot
    }
    public func compileMutationPlan(_ request: XcircuiteMutationPlanCompilationRequest,
                                    baseSnapshot: DesignReadSnapshotView) async throws -> DesignMutationPlan {
        try Task.checkCancellation()
        guard let root else { throw ProfileExecutionError.authorityUnavailable }
        let scope = request.editScope
        guard scope.baseRevision == baseSnapshot.revision,
              scope.databaseID == baseSnapshot.revision.databaseID,
              request.designSchemaBundleDigest == baseSnapshot.designSchemaBundleDigest,
              scope.dependencyRootDigest == baseSnapshot.dependencyRootDigest,
              scope.semanticGraphDigest == baseSnapshot.semanticDependencyGraphDigest else {
            throw ProfileExecutionError.exactDatabaseMismatch("canonical profile base snapshot")
        }
        let bytes = try await XcircuiteVerifiedMutationInputReader(inputSchemaID: context.inputSchemaID,
            inputReader: ProfileMutationInputReader(root: root)).read(for: request)
        let registration = try JSONDecoder().decode(ProfileRegistrationRequest.self, from: Data(bytes))
        guard registration.schemaVersion == 1, registration.profile.database == nil else {
            throw ProfileExecutionError.invalidRequest("fresh standalone profile registration schema")
        }
        let profile = registration.profile
        let resources = LocalPDKAdmissionResources(budget: profile.admissionBudget)
        defer { resources.close() }
        let timing = TimingPDKProfileInspectionSession(limits: try LibertySourceParseLimits(maximumNestingDepth: 64))
        let plan: DesignMutationPlan
        do {
            let inspectors = [
                try PDKProfileInspectorRegistration(format: .spice, parserIdentity: LocalPDKSpiceProfileInspector.parserIdentity,
                    policyIdentity: profile.inspectionPolicyIdentity,
                    inspector: LocalPDKSpiceProfileInspector(policyIdentity: profile.inspectionPolicyIdentity)),
                try PDKProfileInspectorRegistration(format: .liberty, parserIdentity: TimingInspectedLibertySources.parserIdentity,
                    policyIdentity: profile.inspectionPolicyIdentity, inspector: timing),
            ]
            let admitted = try await ProfileExecutionAdmission(projectRoot: root, workspaceSession: nil)
                .admit(profile, inspectors: inspectors, resources: resources)
            try Task.checkCancellation()
            plan = try NativePDKDatabaseProfileIngester().compile(admitted: admitted, sourceBindings: admitted.claim.sourceClosure,
                segmentID: context.segmentID, databaseID: scope.databaseID, baseRevision: scope.baseRevision,
                designSchemaBundleDigest: request.designSchemaBundleDigest, dependencyRootDigest: scope.dependencyRootDigest,
                semanticDependencyGraphDigest: scope.semanticGraphDigest,
                sourceEvidenceDigest: request.mutationInputArtifact.reference.digest, resources: resources)
            withExtendedLifetime(admitted) {}
        } catch {
            await timing.shutdown()
            throw error
        }
        await timing.shutdown()
        try Task.checkCancellation()
        return plan
    }
}
