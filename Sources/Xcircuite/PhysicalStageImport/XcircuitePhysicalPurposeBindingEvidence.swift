import CircuiteFoundation

/// Explicit content-preserving purpose conversion, separate from producer evidence.
public struct XcircuitePhysicalPurposeBindingEvidence: Codable, Sendable, Hashable {
    public let producerDEF: ArtifactReference
    public let canonicalInputDEF: ArtifactReference
    public let originalSnapshot: ArtifactReference
    public let separatedObservationFields: [String]

    public init(producerDEF: ArtifactReference, canonicalInputDEF: ArtifactReference,
                originalSnapshot: ArtifactReference, separatedObservationFields: [String]) {
        self.producerDEF = producerDEF; self.canonicalInputDEF = canonicalInputDEF
        self.originalSnapshot = originalSnapshot
        self.separatedObservationFields = separatedObservationFields
    }
}
