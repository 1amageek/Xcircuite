import Foundation
import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel

public struct ElectricalSignoffInputArtifactManifest: Sendable, Hashable, Codable {
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public var runID: String
    public var stageID: String
    public var inputArtifacts: [FlowArtifactBinding]
    public var manifestDigest: String

    public init(
        runID: String,
        stageID: String,
        inputArtifacts: [FlowArtifactBinding],
        manifestDigest: String? = nil,
        schemaVersion: Int = Self.currentSchemaVersion
    ) throws {
        self.schemaVersion = schemaVersion
        self.runID = runID
        self.stageID = stageID
        self.inputArtifacts = Self.sorted(inputArtifacts)
        self.manifestDigest = try manifestDigest ?? Self.digest(
            runID: runID,
            stageID: stageID,
            inputArtifacts: self.inputArtifacts
        )
    }

    public func validate() throws {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw ElectricalSignoffInputArtifactManifestError.unsupportedSchemaVersion(schemaVersion)
        }
        guard !runID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !stageID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ElectricalSignoffInputArtifactManifestError.invalidIdentity
        }
        guard !inputArtifacts.isEmpty else {
            throw ElectricalSignoffInputArtifactManifestError.emptyInputArtifacts
        }
        var logicalIDs = Set<String>()
        for artifact in inputArtifacts {
            guard logicalIDs.insert(artifact.logicalID).inserted else {
                throw ElectricalSignoffInputArtifactManifestError.duplicateLogicalID(artifact.logicalID)
            }
        }
        let expectedDigest = try Self.digest(
            runID: runID,
            stageID: stageID,
            inputArtifacts: inputArtifacts
        )
        guard expectedDigest == manifestDigest else {
            throw ElectricalSignoffInputArtifactManifestError.digestMismatch(
                expected: expectedDigest,
                actual: manifestDigest
            )
        }
    }

    public static func digest(
        runID: String,
        stageID: String,
        inputArtifacts: [FlowArtifactBinding]
    ) throws -> String {
        let canonical = ("runID=\(runID)\nstageID=\(stageID)" + Self.sorted(inputArtifacts)
            .map { artifact in
                [
                    artifact.logicalID,
                    artifact.reference.id.description,
                    artifact.availabilityDescription,
                    artifact.role.rawValue,
                    artifact.kind.rawValue,
                    artifact.format.rawValue,
                    artifact.reference.digest.hexadecimalValue,
                    String(artifact.reference.byteCount),
                ].joined(separator: "|")
            }
            .joined(separator: "\n"))
        return try SHA256ContentDigester().digest(data: Data(canonical.utf8)).hexadecimalValue
    }

    private static func sorted(_ artifacts: [FlowArtifactBinding]) -> [FlowArtifactBinding] {
        artifacts.sorted { lhs, rhs in
            if lhs.logicalID != rhs.logicalID {
                return lhs.logicalID < rhs.logicalID
            }
            if lhs.reference.id != rhs.reference.id {
                return lhs.reference.id.description < rhs.reference.id.description
            }
            return lhs.availabilityDescription < rhs.availabilityDescription
        }
    }
}
