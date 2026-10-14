import CoreSpiceIO
import CoreSpiceMOSResolution
import Foundation

/// Persisted deterministic frontend root order; identifiers remain scoped to the retained input.
public struct ProfileEvaluationProvenance: Sendable, Hashable, Codable {
    public struct Root: Sendable, Hashable, Codable {
        public let kind: String
        public let identity: UInt32?
        public let invocation: UInt64?
        public let lexicalScope: UInt32?
        public let condition: String?

        private enum CodingKeys: String, CodingKey {
            case kind, identity, invocation, lexicalScope, condition
        }

        init(kind: String, identity: UInt32?, invocation: UInt64?, lexicalScope: UInt32?, condition: String? = nil) {
            self.kind = kind; self.identity = identity; self.invocation = invocation
            self.lexicalScope = lexicalScope; self.condition = condition
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            kind = try container.decode(String.self, forKey: .kind)
            lexicalScope = try container.decodeIfPresent(UInt32.self, forKey: .lexicalScope)
            if kind == "condition" {
                condition = try container.decode(String.self, forKey: .condition)
                guard condition == "ambient" || condition == "nominal" else {
                    throw DecodingError.dataCorruptedError(forKey: .condition, in: container,
                        debugDescription: "A condition root requires ambient or nominal.")
                }
                identity = try container.decodeIfPresent(UInt32.self, forKey: .identity)
                invocation = try container.decodeIfPresent(UInt64.self, forKey: .invocation)
                guard invocation == nil, lexicalScope == nil else {
                    throw DecodingError.dataCorruptedError(forKey: .invocation, in: container,
                        debugDescription: "A global condition root has no invocation or lexical scope.")
                }
            } else {
                identity = try container.decode(UInt32.self, forKey: .identity)
                invocation = try container.decode(UInt64.self, forKey: .invocation)
                condition = nil
            }
        }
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
            case .condition(let condition, let program):
                let name: String
                switch condition {
                case .ambient: name = "ambient"
                case .nominal: name = "nominal"
                }
                return .init(kind: "condition", identity: program?.rawValue, invocation: nil,
                    lexicalScope: nil, condition: name)
            case .binding(let symbol, let invocation):
                return .init(kind: "binding", identity: symbol.rawValue, invocation: invocation, lexicalScope: nil)
            case .program(let program, let invocation, let scope):
                return .init(kind: "program", identity: program.rawValue, invocation: invocation, lexicalScope: scope.rawValue)
            }
        }
    }
}
