import CircuitDesignDatabaseSchema
import Foundation

/// A base circuit with assigned values, before anything is stored.
struct XcircuitePatchedCircuit: Sendable {
    let state: CircuitDatabaseState
    let netlistContent: Data
}
