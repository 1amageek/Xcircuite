import Foundation
import SignoffToolSupport

public struct TimedElectricalSignoffOracleProcessRunner: ElectricalSignoffOracleProcessRunning {
    public init() {}

    public func run(
        executablePath: String,
        arguments: [String],
        workingDirectory: URL,
        timeoutSeconds: Double,
        maximumOutputByteCount: UInt64,
        cleanupTimeoutSeconds: Double,
        control: TimedProcessControl?
    ) async throws -> TimedProcessResult {
        let process = Process()
        process.executableURL = URL(filePath: executablePath)
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory
        return try await TimedProcessRunner(timeoutSeconds: timeoutSeconds,
            maximumOutputByteCount: maximumOutputByteCount, cleanupTimeoutSeconds: cleanupTimeoutSeconds).run(
            process: process,
            control: control
        )
    }
}
