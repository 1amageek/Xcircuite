import Database

public struct XcircuiteDatabaseMonotonicClock: StorageMonotonicClock {
    private let clock: ContinuousClock
    private let origin: ContinuousClock.Instant

    public init() {
        let clock = ContinuousClock()
        self.clock = clock
        origin = clock.now
    }

    public var now: StorageInstant {
        StorageInstant(durationSinceReference: origin.duration(to: clock.now))
    }

    public func sleep(
        until deadline: StorageInstant
    ) async throws(StorageClockError) {
        let delay = now.duration(to: deadline)
        guard delay > .zero else { return }
        do {
            try await clock.sleep(for: delay)
        } catch is CancellationError {
            throw .cancelled
        } catch {
            throw .unavailable
        }
    }
}
