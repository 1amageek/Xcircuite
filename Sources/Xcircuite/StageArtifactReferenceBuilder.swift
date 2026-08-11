import Foundation
import CircuiteFoundation
import CircuiteFoundationCrypto
import CircuiteFoundationFileSystem
import CircuiteFoundationFoundation
import DesignFlowKernel

struct StageArtifactReferenceBuilder: Sendable {
    private let pathBoundary: ProjectPathBoundary

    init(
        pathBoundary: ProjectPathBoundary = ProjectPathBoundary()
    ) {
        self.pathBoundary = pathBoundary
    }

    /// Builds the canonical Foundation artifact reference used by new stage
    /// results. The URL is first reduced to a project-relative location so
    /// the resulting reference remains portable across workspace roots.
    func reference(
        for url: URL,
        projectRoot: URL,
        artifactID: String? = nil,
        role: ArtifactRole = .output,
        kind: ArtifactKind,
        format: ArtifactFormat,
        producer: ProducerIdentity? = nil
    ) throws -> FlowArtifactBinding {
        let relativePath = try pathBoundary.relativePath(for: url, projectRoot: projectRoot)
        let locator = ArtifactLocator(
            location: try ArtifactLocation(workspaceRelativePath: relativePath),
            role: role,
            kind: kind,
            format: format
        )
        let reference = try LocalArtifactReferencer().reference(
            locator,
            relativeTo: projectRoot
        )
        return try FlowArtifactBinding(
            logicalID: try artifactID ?? defaultLogicalID(
                for: reference,
                relativePath: relativePath
            ),
            reference: reference,
            availability: .local(
                artifactID: reference.id,
                rootID: ArtifactRootID(rawValue: "xcircuite-project"),
                relativePath: ArtifactRelativePath(
                    segments: relativePath.split(
                        separator: "/",
                        omittingEmptySubsequences: false
                    ).map(String.init)
                )
            ),
            producer: producer
        )
    }

    func optionalReference(
        for path: String,
        projectRoot: URL,
        artifactID: String? = nil,
        role: ArtifactRole = .output,
        kind: ArtifactKind,
        format: ArtifactFormat,
        producer: ProducerIdentity? = nil
    ) throws -> FlowArtifactBinding? {
        guard !path.isEmpty else {
            return nil
        }
        let url = URL(filePath: path)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            return nil
        }
        return try reference(
            for: url,
            projectRoot: projectRoot,
            artifactID: artifactID,
            role: role,
            kind: kind,
            format: format,
            producer: producer
        )
    }

    private func defaultLogicalID(
        for reference: ArtifactReference,
        relativePath: String
    ) throws -> String {
        let identity = [
            reference.id.description,
            reference.descriptor.role.rawValue,
            reference.descriptor.kind.rawValue,
            reference.descriptor.format.rawValue,
            relativePath,
        ].joined(separator: "\u{001E}")
        let digest = try SHA256ContentDigester().digest(
            data: Data(identity.utf8)
        )
        return "artifact-\(digest.hexadecimalValue)"
    }

}
