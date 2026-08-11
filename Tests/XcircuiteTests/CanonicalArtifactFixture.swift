import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation

private enum CanonicalArtifactFixtureError: Error {
    case absoluteBindingPath(String)
}

func fixtureArtifactReference(
    artifactID: String? = nil,
    path: String,
    kind: ArtifactKind,
    format: ArtifactFormat,
    sha256: String? = nil,
    byteCount: UInt64? = nil,
    role: ArtifactRole = .input
) throws -> ArtifactReference {
    return try ArtifactReference(
        digest: ContentDigest(
            algorithm: .sha256,
            hexadecimalValue: sha256 ?? syntheticFixtureDigest(logicalID: artifactID)
        ),
        byteCount: byteCount ?? 0,
        descriptor: ArtifactDescriptor(role: role, kind: kind, format: format)
    )
}

private func syntheticFixtureDigest(logicalID: String?) -> String {
    let source = Array((logicalID ?? "artifact").utf8)
    var digest = [UInt8](repeating: 0, count: 32)
    for (index, byte) in source.enumerated() {
        let slot = index % digest.count
        digest[slot] = digest[slot] &+ byte &+ UInt8(truncatingIfNeeded: index)
    }
    return digest.map { String(format: "%02x", $0) }.joined()
}

func fixtureArtifactBinding(
    artifactID: String,
    path: String,
    kind: ArtifactKind,
    format: ArtifactFormat,
    sha256: String? = nil,
    byteCount: UInt64? = nil,
    role: ArtifactRole = .input
) throws -> FlowArtifactBinding {
    guard !path.hasPrefix("/") else {
        throw CanonicalArtifactFixtureError.absoluteBindingPath(path)
    }
    let reference = try fixtureArtifactReference(
        path: path,
        kind: kind,
        format: format,
        sha256: sha256,
        byteCount: byteCount,
        role: role
    )
    let relativePath = try ArtifactRelativePath(
        segments: path.split(separator: "/").map(String.init)
    )
    return try FlowArtifactBinding(
        logicalID: artifactID,
        reference: reference,
        availability: .local(
            artifactID: reference.id,
            rootID: try ArtifactRootID(rawValue: "xcircuite-test-workspace"),
            relativePath: relativePath
        )
    )
}

func fixtureArtifactReference(
    artifactID: String? = nil,
    path: String,
    kind: ArtifactKind,
    format: ArtifactFormat,
    sha256: String? = nil,
    byteCount: Int,
    role: ArtifactRole = .input
) throws -> ArtifactReference {
    try fixtureArtifactReference(
        artifactID: artifactID,
        path: path,
        kind: kind,
        format: format,
        sha256: sha256,
        byteCount: UInt64(max(byteCount, 0)),
        role: role
    )
}

func fixtureArtifactReference(
    artifactID: String? = nil,
    path: String,
    kind: ArtifactKind,
    format: ArtifactFormat,
    sha256: String? = nil,
    byteCount: Int64,
    role: ArtifactRole = .input
) throws -> ArtifactReference {
    try fixtureArtifactReference(
        artifactID: artifactID,
        path: path,
        kind: kind,
        format: format,
        sha256: sha256,
        byteCount: UInt64(max(byteCount, 0)),
        role: role
    )
}

func fixtureSHA256(data: Data) throws -> String {
    try SHA256ContentDigester().digest(data: data).hexadecimalValue
}
