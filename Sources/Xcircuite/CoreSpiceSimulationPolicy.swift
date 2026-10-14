import CoreSpiceDiodeContracts
import CoreSpiceEvaluationContracts
import CoreSpiceIO

/// Caller-owned ordinary SPICE execution policy, retained by the flow factory.
public struct CoreSpiceSimulationPolicy: Sendable, Hashable, Codable {
    /// Schema-8 ordinary entries predating persisted policy retain the host's standard defaults.
    public static let legacyStandard = CoreSpiceSimulationPolicy()
    public let diodeInputProfile: String
    public let maximumDiodeRetainedBytes: UInt64
    public let maximumDiodeTemporaryBytes: UInt64
    public let maximumDiodeWorkUnits: UInt64
    public let diodeAnalysisCapabilities: UInt8
    public let defaultTemperatureCelsius: Double
    public let defaultNominalTemperatureCelsius: Double
    public let ambientTemperatureOverrideCelsius: Double?
    public let nominalTemperatureOverrideCelsius: Double?

    public enum PolicyError: Error, Sendable, Equatable {
        case invalidDiodeInputProfile(String)
        case invalidDiodeAnalysisCapabilities(UInt8)
        case missingDiodeAnalysisCapabilities(required: UInt8, permitted: UInt8)
    }

    public init(diodeInputProfile: String = "genericDiodeV1",
        maximumDiodeRetainedBytes: UInt64 = 1024 * 1024,
        maximumDiodeTemporaryBytes: UInt64 = 1024 * 1024,
        maximumDiodeWorkUnits: UInt64 = 1000000,
        diodeAnalysisCapabilities: UInt8 = DiodeAnalysisCapabilities.all.rawValue,
        defaultTemperatureCelsius: Double = 27, defaultNominalTemperatureCelsius: Double = 27,
        ambientTemperatureOverrideCelsius: Double? = nil, nominalTemperatureOverrideCelsius: Double? = nil) {
        self.diodeInputProfile = diodeInputProfile
        self.maximumDiodeRetainedBytes = maximumDiodeRetainedBytes
        self.maximumDiodeTemporaryBytes = maximumDiodeTemporaryBytes
        self.maximumDiodeWorkUnits = maximumDiodeWorkUnits
        self.diodeAnalysisCapabilities = diodeAnalysisCapabilities
        self.defaultTemperatureCelsius = defaultTemperatureCelsius
        self.defaultNominalTemperatureCelsius = defaultNominalTemperatureCelsius
        self.ambientTemperatureOverrideCelsius = ambientTemperatureOverrideCelsius
        self.nominalTemperatureOverrideCelsius = nominalTemperatureOverrideCelsius
    }

    func diodeProfile() throws -> DiodeInputProfile {
        switch diodeInputProfile {
        case "coreDiodeV1": return .coreDiodeV1
        case "genericDiodeV1": return .genericDiodeV1
        default: throw PolicyError.invalidDiodeInputProfile(diodeInputProfile)
        }
    }
    func diodeLimits() throws -> DiodePreparationLimits {
        try .init(maximumRetainedBytes: maximumDiodeRetainedBytes,
            maximumTemporaryBytes: maximumDiodeTemporaryBytes, maximumWorkUnits: maximumDiodeWorkUnits)
    }
    func diodeAnalyses(required: DiodeAnalysisCapabilities) throws -> DiodeAnalysisCapabilities {
        let permitted = DiodeAnalysisCapabilities(rawValue: diodeAnalysisCapabilities)
        guard permitted.subtracting(.all).isEmpty else {
            throw PolicyError.invalidDiodeAnalysisCapabilities(diodeAnalysisCapabilities)
        }
        guard permitted.isSuperset(of: required) else {
            throw PolicyError.missingDiodeAnalysisCapabilities(required: required.rawValue, permitted: permitted.rawValue)
        }
        return permitted
    }
    func temperaturePolicy() throws -> NetlistTemperaturePolicy {
        .init(defaults: .init(ambient: try TemperatureCelsius(defaultTemperatureCelsius).kelvin,
            nominal: try TemperatureCelsius(defaultNominalTemperatureCelsius).kelvin),
            ambientOverride: try ambientTemperatureOverrideCelsius.map { try TemperatureCelsius($0).kelvin },
            nominalOverride: try nominalTemperatureOverrideCelsius.map { try TemperatureCelsius($0).kelvin })
    }
}
