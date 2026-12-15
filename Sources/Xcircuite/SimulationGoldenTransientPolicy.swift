import CoreSpice
import Foundation

/// Caller-selected controls for native transient corpus runs.
public struct SimulationGoldenTransientPolicy: Codable, Sendable, Hashable {
    public enum PolicyError: Error, Equatable, LocalizedError {
        case invalidGridResolution(UInt32)
        case conflictingSourceOptions

        public var errorDescription: String? {
            switch self {
            case .invalidGridResolution(let value):
                return "Transient grid resolution must be at least two. Received \(value)."
            case .conflictingSourceOptions:
                return "Explicit transient policy conflicts with source grid or execution limits."
            }
        }
    }

    public let gradedGridResolution: UInt32
    public let limits: TransientExecutionLimits

    public init(gradedGridResolution: UInt32, limits: TransientExecutionLimits) throws {
        guard gradedGridResolution >= 2 else {
            throw PolicyError.invalidGridResolution(gradedGridResolution)
        }
        try limits.validate()
        self.gradedGridResolution = gradedGridResolution
        self.limits = limits
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let resolution = try values.decode(UInt32.self, forKey: .gradedGridResolution)
        let limits = try values.decode(TransientExecutionLimits.self, forKey: .limits)
        try self.init(gradedGridResolution: resolution, limits: limits)
    }
}
