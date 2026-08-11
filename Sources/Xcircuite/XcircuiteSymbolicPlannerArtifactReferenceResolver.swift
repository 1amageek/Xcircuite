import Foundation
import CircuiteFoundation
import DesignFlowKernel

struct XcircuiteSymbolicPlannerArtifactReferenceResolver: Sendable {
    private let workspaceStore: XcircuiteWorkspaceStore

    init(workspaceStore: XcircuiteWorkspaceStore) {
        self.workspaceStore = workspaceStore
    }

    func runManifest(runID: String) async throws -> FlowRunManifest {
        return try await workspaceStore.loadRunManifest(runID: runID)
    }

    func uniqueManifestArtifact(
        artifactID: String,
        field: String,
        expectedFormat: ArtifactFormat,
        manifest: FlowRunManifest,
        runID: String,
        projectRoot: URL
    ) async throws -> FlowArtifactBinding {
        let matches = manifest.artifacts.filter { $0.artifactID == artifactID }
        guard !matches.isEmpty else {
            throw XcircuiteSymbolicPlannerSolverError.artifactNotFound(
                runID: runID,
                artifactID: artifactID
            )
        }
        guard matches.count == 1 else {
            throw XcircuiteSymbolicPlannerSolverError.duplicateArtifactReference(
                runID: runID,
                artifactID: artifactID,
                count: matches.count
            )
        }
        let binding = matches[0]
        try validateArtifactReferenceShape(
            binding,
            field: field,
            expectedFormat: expectedFormat,
            runID: runID
        )
        try await validateArtifactIntegrity(binding, field: field)
        return binding
    }

    func projectFileReference(
        path: String,
        artifactID: String? = nil,
        field: String,
        expectedFormat: ArtifactFormat,
        runID: String,
        projectRoot: URL
    ) async throws -> FlowArtifactBinding {
        let binding = try await workspaceStore.makeArtifactBinding(
            forProjectRelativePath: path,
            logicalID: artifactID,
            kind: .other,
            format: expectedFormat
        )
        try validateArtifactReferenceShape(
            binding,
            field: field,
            expectedFormat: expectedFormat,
            runID: runID
        )
        try await validateArtifactIntegrity(binding, field: field)
        return binding
    }

    func projectArtifactReference(
        path: String,
        artifactID: String? = nil,
        field: String,
        expectedFormat: ArtifactFormat,
        runID: String,
        projectRoot: URL
    ) async throws -> FlowArtifactBinding {
        try await projectFileReference(
            path: path,
            artifactID: artifactID,
            field: field,
            expectedFormat: expectedFormat,
            runID: runID,
            projectRoot: projectRoot
        )
    }

    func uniqueManifestArtifactReference(
        artifactID: String,
        field: String,
        expectedFormat: ArtifactFormat,
        manifest: FlowRunManifest,
        runID: String,
        projectRoot: URL
    ) async throws -> FlowArtifactBinding {
        try await uniqueManifestArtifact(
            artifactID: artifactID,
            field: field,
            expectedFormat: expectedFormat,
            manifest: manifest,
            runID: runID,
            projectRoot: projectRoot
        )
    }

    func verifiedArtifactReference(
        _ reference: ArtifactReference,
        field: String,
        expectedFormat: ArtifactFormat,
        runID: String,
        projectRoot: URL
    ) async throws -> FlowArtifactBinding {
        let manifest = try await runManifest(runID: runID)
        let matches = manifest.artifacts.filter { $0.reference.id == reference.id }
        guard matches.count == 1, let binding = matches.first else {
            throw XcircuiteSymbolicPlannerSolverError.artifactIntegrityFailed(
                field: field,
                artifactID: reference.id.description,
                path: reference.id.description,
                status: .missingArtifact,
                message: "Embedded content identity must resolve to exactly one run-manifest binding; resolved \(matches.count)."
            )
        }
        try validateArtifactReferenceShape(
            binding,
            field: field,
            expectedFormat: expectedFormat,
            runID: runID
        )
        guard binding.reference == reference else {
            throw XcircuiteSymbolicPlannerSolverError.artifactIntegrityFailed(
                field: field,
                artifactID: binding.logicalID,
                path: binding.availabilityDescription,
                status: .sha256Mismatch,
                message: "Embedded artifact reference does not match the run-manifest content identity."
            )
        }
        try await validateArtifactIntegrity(binding, field: field)
        return binding
    }

    func verifiedBinding(
        _ binding: FlowArtifactBinding,
        field: String,
        expectedFormat: ArtifactFormat,
        runID: String
    ) async throws -> FlowArtifactBinding {
        try validateArtifactReferenceShape(
            binding,
            field: field,
            expectedFormat: expectedFormat,
            runID: runID
        )
        try await validateArtifactIntegrity(binding, field: field)
        return binding
    }

    private func validateArtifactReferenceShape(
        _ binding: FlowArtifactBinding,
        field: String,
        expectedFormat: ArtifactFormat,
        runID: String
    ) throws {
        guard binding.format == expectedFormat else {
            throw XcircuiteSymbolicPlannerSolverError.invalidArtifactReference(
                field: field,
                path: binding.availabilityDescription,
                reason: "expected format \(expectedFormat.rawValue), got \(binding.format.rawValue)"
            )
        }
        guard binding.kind == .other else {
            throw XcircuiteSymbolicPlannerSolverError.invalidArtifactReference(
                field: field,
                path: binding.availabilityDescription,
                reason: "expected file kind \(ArtifactKind.other.rawValue), got \(binding.kind.rawValue)"
            )
        }
    }

    private func validateArtifactIntegrity(
        _ binding: FlowArtifactBinding,
        field: String
    ) async throws {
        let integrity = await workspaceStore.verifyArtifact(binding)
        guard integrity.isVerified else {
            throw XcircuiteSymbolicPlannerSolverError.artifactIntegrityFailed(
                field: field,
                artifactID: binding.logicalID,
                path: binding.availabilityDescription,
                status: integrity.flowVerificationStatus,
                message: integrity.diagnosticMessage
            )
        }
    }
}
