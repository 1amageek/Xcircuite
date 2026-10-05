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

    internal static func distinctAvailabilityBindings<Bindings: Sequence>(
        for reference: ArtifactReference,
        in bindings: Bindings
    ) -> [FlowArtifactBinding] where Bindings.Element == FlowArtifactBinding {
        var representatives: [ArtifactAvailability: [ProducerIdentity?: FlowArtifactBinding]] = [:]
        for binding in bindings where binding.reference == reference {
            let current = representatives[binding.availability]?[binding.producer]
            if let current, current.logicalID <= binding.logicalID { continue }
            representatives[binding.availability, default: [:]][binding.producer] = binding
        }
        return representatives.values.flatMap(\.values).sorted {
            if $0.availabilityDescription != $1.availabilityDescription {
                return $0.availabilityDescription < $1.availabilityDescription
            }
            return $0.logicalID < $1.logicalID
        }
    }
}
