import Foundation
import LogicEngineCore

/// An immutable flow observation; only Runtime replay supplies proof authority.
struct ActualCellEquivalenceObservation: Encodable, Sendable {
    let schemaVersion = 3
    let runID: String
    let receipt: LogicArtifactBinding
    let proof: LogicArtifactBinding
    let proofKind: String
}
