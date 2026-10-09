import DesignFlowKernel
import Foundation

/// Retained failure data is evidence, not execution completion or reuse authority.
public struct ProfileExecutionFailure: Error, Sendable, Equatable, Codable {
    public let schemaVersion: Int
    public let stageID: String
    public let phase: ProfileExecutionFailurePhase
    public let causes: [ProfileExecutionFailureCause]
    public let artifacts: [FlowArtifactBinding]
    public let diagnostic: FlowDiagnostic

    init(stageID: String, phase: ProfileExecutionFailurePhase, error: any Error, artifacts: [FlowArtifactBinding] = []) {
        if let failure = error as? Self, failure.stageID == stageID {
            self = failure
        } else {
            self.init(stageID: stageID, phase: phase, causes: ProfileExecutionFailureClassifier().causes(error), artifacts: artifacts)
        }
    }

    init(stageID: String, phase: ProfileExecutionFailurePhase, causes: [ProfileExecutionFailureCause], artifacts: [FlowArtifactBinding] = []) {
        precondition(!causes.isEmpty)
        schemaVersion = 1
        self.stageID = stageID
        self.phase = phase
        self.causes = causes
        self.artifacts = artifacts
        let cause = causes[causes.count - 1]
        let details = cause.context.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ", ")
        let code = Self.diagnosticCode(causes)
        diagnostic = .init(severity: .error, code: code,
            message: "Profile stage failed during \(phase.rawValue): \(code)" + (details.isEmpty ? "" : " (\(details))"))
    }

    private enum CodingKeys: String, CodingKey { case schemaVersion, stageID, phase, causes, artifacts, diagnostic }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try values.decode(Int.self, forKey: .schemaVersion)
        stageID = try values.decode(String.self, forKey: .stageID)
        phase = try values.decode(ProfileExecutionFailurePhase.self, forKey: .phase)
        causes = try values.decode([ProfileExecutionFailureCause].self, forKey: .causes)
        artifacts = try values.decode([FlowArtifactBinding].self, forKey: .artifacts)
        diagnostic = try values.decode(FlowDiagnostic.self, forKey: .diagnostic)
        guard schemaVersion == 1, !stageID.isEmpty, !causes.isEmpty,
              causes.allSatisfy({ !$0.code.isEmpty }), diagnostic.severity == .error,
              diagnostic.code == Self.diagnosticCode(causes) else {
            throw DecodingError.dataCorruptedError(forKey: .schemaVersion, in: values,
                debugDescription: "Invalid profile failure schema or diagnostic projection")
        }
    }

    private static func diagnosticCode(_ causes: [ProfileExecutionFailureCause]) -> String {
        causes.last { $0.code != "PROFILE_UNCLASSIFIED_CAUSE" }?.code ?? "PROFILE_UNCLASSIFIED_CAUSE"
    }
}
