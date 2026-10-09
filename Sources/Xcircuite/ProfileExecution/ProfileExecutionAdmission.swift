import CircuiteFoundation
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import PDKCore
import PDKDesignDatabaseRuntimeAdapter
import PDKProfileAdmission

struct ProfileExecutionAdmission {
    let projectRoot: URL
    let workspaceSession: XcircuiteWorkspaceSession?

    func admit(_ profile: ProfileExecutionProfileRequest, inspectors: [PDKProfileInspectorRegistration],
               resources: LocalPDKAdmissionResources) async throws -> AdmittedPDKProfile {
        guard !profile.requirementIDs.isEmpty, !profile.inspectionPolicyIdentity.isEmpty,
              Set(profile.sources.map(\.key)).count == profile.sources.count else { throw ProfileExecutionError.invalidRequest("profile selection") }
        var roots: [PDKProfileAuthorizedRoot] = []
        var rootIDs: [URL: ArtifactRootID] = [:]
        func exact(_ binding: FlowArtifactBinding) throws -> PDKProfileExactBinding {
            let url = try binding.localLocator().location.resolvedFileURL(relativeTo: projectRoot)
            let directory = url.deletingLastPathComponent().standardizedFileURL
            let id: ArtifactRootID
            if let existing = rootIDs[directory] {
                id = existing
            } else {
                id = try ArtifactRootID(rawValue: "profile-host-root-" + String(roots.count))
                roots.append(try .init(rootID: id, rootURL: directory))
                rootIDs[directory] = id
            }
            return try .init(reference: binding.reference, rootID: id,
                             relativePath: ArtifactRelativePath(segments: [url.lastPathComponent]), budget: profile.accessBudget)
        }
        let definition = try exact(profile.definition)
        let manifest = try exact(profile.manifest)
        let sources = try profile.sources.map { source -> PDKProfileSourceBinding in
            let binding = try exact(source.binding)
            return .init(sourceKey: source.key, logicalRoute: source.logicalRoute, rootID: binding.rootID,
                             relativePath: binding.relativePath, budget: profile.accessBudget)
        }
        let request = PDKProfileAdmissionRequest(definition: definition, manifest: manifest, roots: roots, sources: sources,
                                                budget: profile.admissionBudget, inspectionPolicyIdentity: profile.inspectionPolicyIdentity)
        let admitter = LocalPDKProfileAdmitter(inspectors: inspectors)
        let admitted: AdmittedPDKProfile
        if let scope = profile.database {
            guard let workspaceSession else { throw ProfileExecutionError.authorityUnavailable }
            let handle = try await workspaceSession.handle(for: scope.mountID)
            guard handle.databaseID == scope.databaseID, scope.revision.databaseID == scope.databaseID,
                  handle.authorizationGrants.contains(.read) else { throw ProfileExecutionError.exactDatabaseMismatch("database/read authority") }
            let snapshot = try await handle.openSnapshot(at: scope.revision)
            let retained: PDKDatabaseRetainedProfile
            do {
                guard snapshot.revision == scope.revision, snapshot.dependencyRootDigest == scope.dependencyLockDigest else {
                    throw ProfileExecutionError.exactDatabaseMismatch("revision/dependency lock")
                }
                guard let value = try await NativePDKDatabaseProfileReader().readProfile(from: snapshot, budget: scope.readBudget.budget()),
                      value.revision == scope.revision, value.facetRootDigest == scope.facetRootDigest else {
                    throw ProfileExecutionError.exactDatabaseMismatch("profile facet")
                }
                retained = value
            } catch {
                let termination = await snapshot.close()
                guard termination == .closed else { throw ProfileExecutionError.cleanupFailed("read: \(error); snapshot: \(termination)") }
                throw error
            }
            let termination = await snapshot.close()
            guard termination == .closed else { throw ProfileExecutionError.cleanupFailed("snapshot: \(termination)") }
            admitted = try await NativePDKDatabaseProfileReplayer(admitter: admitter).replay(retained, request: request, resources: resources)
        } else {
            admitted = try await admitter.admit(request, resources: resources)
        }
        guard admitted.claim.semanticSelectionDigest == profile.expectedProfileIdentity else { throw ProfileExecutionError.profileMismatch }
        return admitted
    }
}
