import CoreSpice
import Synchronization

/// Copyable task transport with exclusive, exactly-once extraction of the executable owner.
final class ProfileNativeSimulationOwner: Sendable {
    private let owner: Mutex<PreparedNativeSPICESimulation?>
    init(_ owner: consuming PreparedNativeSPICESimulation) { self.owner = Mutex(consume owner) }
    func take() throws(ProfileExecutionError) -> PreparedNativeSPICESimulation {
        try owner.withLock { value throws(ProfileExecutionError) in
            guard let result = value.take() else { throw .preparationMismatch("native owner already consumed") }
            return consume result
        }
    }
}
