import Foundation
import SignoffToolSupport

public protocol ElectricalSignoffOracleProcessRunning: Sendable {
    func run(
        executablePath: String,
        arguments: [String],
        workingDirectory: URL,
        timeoutSeconds: Double,
        maximumOutputByteCount: UInt64,
        cleanupTimeoutSeconds: Double,
        control: TimedProcessControl?
    ) async throws -> TimedProcessResult
}
