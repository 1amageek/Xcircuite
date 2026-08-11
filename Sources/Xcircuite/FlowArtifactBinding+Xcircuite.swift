import CircuiteFoundation
import CircuiteFoundationFoundation
import DesignFlowKernel

public extension FlowArtifactBinding {
    var artifactID: String { logicalID }
    var digest: ContentDigest { reference.digest }
    var byteCount: UInt64 { reference.byteCount }

    var path: String {
        switch availability {
        case .local(_, _, let relativePath):
            relativePath.stringValue
        case .service:
            availabilityDescription
        }
    }

    func localLocator() throws -> ArtifactLocator {
        let relativePath = try requireLocalRelativePath()
        return ArtifactLocator(
            location: try ArtifactLocation(workspaceRelativePath: relativePath.stringValue),
            role: role,
            kind: kind,
            format: format
        )
    }
}
