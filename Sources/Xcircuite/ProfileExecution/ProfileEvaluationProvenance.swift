import CoreSpiceIO
import CoreSpiceMOSResolution
import Foundation

/// Persisted deterministic frontend root order; identifiers remain scoped to the retained input.
public struct ProfileEvaluationProvenance: Sendable, Hashable, Codable {
    public struct Root: Sendable, Hashable, Codable {
        public let kind: String
        public let identity: UInt32
        public let invocation: UInt64
        public let lexicalScope: UInt32?
    }
    public let profile: String
    public let seed: UInt64
    public let randomGeneratorVersion: String
    public let evaluatorVersion: String
    public let randomDraws: UInt64
    public let roots: [Root]
    init(_ provenance: NetlistEvaluationProvenance) {
        profile = provenance.profile.rawValue; seed = provenance.seed
        randomGeneratorVersion = provenance.randomGeneratorVersion
        evaluatorVersion = provenance.evaluation.evaluatorVersion; randomDraws = provenance.randomDraws
        roots = provenance.rootVisits.map { visit in
            switch visit {
            case .binding(let symbol, let invocation):
                return .init(kind: "binding", identity: symbol.rawValue, invocation: invocation, lexicalScope: nil)
            case .program(let program, let invocation, let scope):
                return .init(kind: "program", identity: program.rawValue, invocation: invocation, lexicalScope: scope.rawValue)
            }
        }
    }
}
