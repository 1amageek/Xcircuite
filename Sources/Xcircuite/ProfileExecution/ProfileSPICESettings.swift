import CoreSpice
import CoreSpiceDiodeContracts
import CoreSpiceEvaluationContracts
import CoreSpiceIO
import Foundation

public struct ProfileSPICESettings: Sendable, Hashable, Codable {
    public static let defaultMaximumSavedScalars = 524_288
    public struct Supply: Sendable, Hashable, Codable {
        public let sourceName: String
        public let positiveNode: Int
        public let negativeNode: Int
        public init(sourceName: String, positiveNode: Int, negativeNode: Int) {
            self.sourceName = sourceName; self.positiveNode = positiveNode; self.negativeNode = negativeNode
        }
    }
    public let diodeInputProfile: String
    public let maximumDiodeRetainedBytes: UInt64
    public let maximumDiodeTemporaryBytes: UInt64
    public let maximumDiodeWorkUnits: UInt64
    public let diodeAnalysisCapabilities: UInt8
    public let defaultNominalTemperatureCelsius: Double
    public let ambientTemperatureOverrideCelsius: Double?
    public let nominalTemperatureOverrideCelsius: Double?
    public let mosInputProfile: String
    public let randomSeed: UInt64
    public let maximumMOSRetainedBytes: UInt64
    public let maximumMOSTemporaryBytes: UInt64
    public let maximumMOSDiagnosticBytes: UInt64
    public let maximumMOSWorkUnits: UInt64
    public let analysisIndex: Int?
    public let supplies: [Supply]
    public let conditionPolicy: String
    public let referenceTemperatureCelsius: Double?
    public let referenceSupplyVoltage: Double?
    public let defaultTemperatureCelsius: Double
    public let maximumIncludeDepth: Int
    public let maximumElements: Int
    public let maximumSweepPoints: Int
    public let maximumPageByteCount: UInt64
    public let maximumFrontendRetainedBytes: UInt64
    public let maximumTransformBytes: UInt64
    public let maximumLiveBytes: UInt64
    public let maximumTemporaryBytes: UInt64
    public let maximumWorkUnits: UInt64
    public let maximumHashedBytes: UInt64
    public let maximumDeviceCount: Int
    public let maximumMatrixDimension: Int
    public let maximumAllocationBytes: UInt64
    public let maximumAcceptedSteps: Int
    public let maximumSolveAttempts: Int
    public let maximumNewtonIterations: Int
    public let maximumSavedScalars: Int
    public let maximumBreakpoints: Int
    private enum CodingKeys: String, CodingKey {
        case diodeInputProfile
        case maximumDiodeRetainedBytes
        case maximumDiodeTemporaryBytes
        case maximumDiodeWorkUnits
        case diodeAnalysisCapabilities
        case defaultNominalTemperatureCelsius
        case ambientTemperatureOverrideCelsius
        case nominalTemperatureOverrideCelsius
        case mosInputProfile
        case randomSeed
        case maximumMOSRetainedBytes
        case maximumMOSTemporaryBytes
        case maximumMOSDiagnosticBytes
        case maximumMOSWorkUnits
        case analysisIndex
        case supplies
        case conditionPolicy
        case referenceTemperatureCelsius
        case referenceSupplyVoltage
        case defaultTemperatureCelsius
        case maximumIncludeDepth
        case maximumElements
        case maximumSweepPoints
        case maximumPageByteCount
        case maximumFrontendRetainedBytes
        case maximumTransformBytes
        case maximumLiveBytes
        case maximumTemporaryBytes
        case maximumWorkUnits
        case maximumHashedBytes
        case maximumDeviceCount
        case maximumMatrixDimension
        case maximumAllocationBytes
        case maximumAcceptedSteps
        case maximumSolveAttempts
        case maximumNewtonIterations
        case maximumSavedScalars
        case maximumBreakpoints
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let hasExplicitPolicy = container.contains(.diodeInputProfile) || container.contains(.maximumDiodeRetainedBytes) || container.contains(.maximumDiodeTemporaryBytes) || container.contains(.maximumDiodeWorkUnits) || container.contains(.diodeAnalysisCapabilities) || container.contains(.defaultNominalTemperatureCelsius) || container.contains(.ambientTemperatureOverrideCelsius) || container.contains(.nominalTemperatureOverrideCelsius)
        if hasExplicitPolicy {
            diodeInputProfile = try container.decode(String.self, forKey: .diodeInputProfile)
            maximumDiodeRetainedBytes = try container.decode(UInt64.self, forKey: .maximumDiodeRetainedBytes)
            maximumDiodeTemporaryBytes = try container.decode(UInt64.self, forKey: .maximumDiodeTemporaryBytes)
            maximumDiodeWorkUnits = try container.decode(UInt64.self, forKey: .maximumDiodeWorkUnits)
            diodeAnalysisCapabilities = try container.decode(UInt8.self, forKey: .diodeAnalysisCapabilities)
            defaultNominalTemperatureCelsius = try container.decode(Double.self, forKey: .defaultNominalTemperatureCelsius)
            ambientTemperatureOverrideCelsius = container.contains(.ambientTemperatureOverrideCelsius) ? try container.decode(Double.self, forKey: .ambientTemperatureOverrideCelsius) : nil
            nominalTemperatureOverrideCelsius = container.contains(.nominalTemperatureOverrideCelsius) ? try container.decode(Double.self, forKey: .nominalTemperatureOverrideCelsius) : nil
        } else {
            let legacy = CoreSpiceSimulationPolicy.legacyStandard
            diodeInputProfile = legacy.diodeInputProfile
            maximumDiodeRetainedBytes = legacy.maximumDiodeRetainedBytes
            maximumDiodeTemporaryBytes = legacy.maximumDiodeTemporaryBytes
            maximumDiodeWorkUnits = legacy.maximumDiodeWorkUnits
            diodeAnalysisCapabilities = legacy.diodeAnalysisCapabilities
            defaultNominalTemperatureCelsius = legacy.defaultNominalTemperatureCelsius
            ambientTemperatureOverrideCelsius = legacy.ambientTemperatureOverrideCelsius
            nominalTemperatureOverrideCelsius = legacy.nominalTemperatureOverrideCelsius
        }
        mosInputProfile = try container.decode(String.self, forKey: .mosInputProfile)
        randomSeed = try container.decode(UInt64.self, forKey: .randomSeed)
        maximumMOSRetainedBytes = try container.decode(UInt64.self, forKey: .maximumMOSRetainedBytes)
        maximumMOSTemporaryBytes = try container.decode(UInt64.self, forKey: .maximumMOSTemporaryBytes)
        maximumMOSDiagnosticBytes = try container.decode(UInt64.self, forKey: .maximumMOSDiagnosticBytes)
        maximumMOSWorkUnits = try container.decode(UInt64.self, forKey: .maximumMOSWorkUnits)
        analysisIndex = try container.decodeIfPresent(Int.self, forKey: .analysisIndex)
        supplies = try container.decode([Supply].self, forKey: .supplies)
        conditionPolicy = try container.decode(String.self, forKey: .conditionPolicy)
        referenceTemperatureCelsius = try container.decodeIfPresent(Double.self, forKey: .referenceTemperatureCelsius)
        referenceSupplyVoltage = try container.decodeIfPresent(Double.self, forKey: .referenceSupplyVoltage)
        defaultTemperatureCelsius = try container.decode(Double.self, forKey: .defaultTemperatureCelsius)
        maximumIncludeDepth = try container.decode(Int.self, forKey: .maximumIncludeDepth)
        maximumElements = try container.decode(Int.self, forKey: .maximumElements)
        maximumSweepPoints = try container.decode(Int.self, forKey: .maximumSweepPoints)
        maximumPageByteCount = try container.decode(UInt64.self, forKey: .maximumPageByteCount)
        maximumFrontendRetainedBytes = try container.decode(UInt64.self, forKey: .maximumFrontendRetainedBytes)
        maximumTransformBytes = try container.decode(UInt64.self, forKey: .maximumTransformBytes)
        maximumLiveBytes = try container.decode(UInt64.self, forKey: .maximumLiveBytes)
        maximumTemporaryBytes = try container.decode(UInt64.self, forKey: .maximumTemporaryBytes)
        maximumWorkUnits = try container.decode(UInt64.self, forKey: .maximumWorkUnits)
        maximumHashedBytes = try container.decode(UInt64.self, forKey: .maximumHashedBytes)
        maximumDeviceCount = try container.decode(Int.self, forKey: .maximumDeviceCount)
        maximumMatrixDimension = try container.decode(Int.self, forKey: .maximumMatrixDimension)
        maximumAllocationBytes = try container.decode(UInt64.self, forKey: .maximumAllocationBytes)
        maximumAcceptedSteps = try container.decode(Int.self, forKey: .maximumAcceptedSteps)
        maximumSolveAttempts = try container.decode(Int.self, forKey: .maximumSolveAttempts)
        maximumNewtonIterations = try container.decode(Int.self, forKey: .maximumNewtonIterations)
        maximumSavedScalars = try container.decode(Int.self, forKey: .maximumSavedScalars)
        maximumBreakpoints = try container.decode(Int.self, forKey: .maximumBreakpoints)
    }
    public init(diodeInputProfile: String = "genericDiodeV1",
                maximumDiodeRetainedBytes: UInt64 = 1024 * 1024,
                maximumDiodeTemporaryBytes: UInt64 = 1024 * 1024,
                maximumDiodeWorkUnits: UInt64 = 1000000,
                diodeAnalysisCapabilities: UInt8 = DiodeAnalysisCapabilities.all.rawValue,
                defaultNominalTemperatureCelsius: Double = 27,
                ambientTemperatureOverrideCelsius: Double? = nil,
                nominalTemperatureOverrideCelsius: Double? = nil,
                mosInputProfile: String = "pinnedNgspiceNormalV1", randomSeed: UInt64 = 0,
                maximumMOSRetainedBytes: UInt64 = 1024 * 1024, maximumMOSTemporaryBytes: UInt64 = 1024 * 1024,
                maximumMOSDiagnosticBytes: UInt64 = 65536, maximumMOSWorkUnits: UInt64 = 1000000,
                analysisIndex: Int? = nil, supplies: [Supply] = [], conditionPolicy: String = "recordActual",
                referenceTemperatureCelsius: Double? = nil, referenceSupplyVoltage: Double? = nil,
                defaultTemperatureCelsius: Double = 27, maximumIncludeDepth: Int = 32,
                maximumElements: Int = 16384, maximumSweepPoints: Int = 10000, maximumPageByteCount: UInt64 = 4096,
                maximumFrontendRetainedBytes: UInt64 = 16_777_216,
                maximumTransformBytes: UInt64 = 134_217_728, maximumLiveBytes: UInt64 = 128 * 1024 * 1024,
                maximumTemporaryBytes: UInt64 = 128 * 1024 * 1024, maximumWorkUnits: UInt64 = 1000000000,
                maximumHashedBytes: UInt64 = 64 * 1024 * 1024, maximumDeviceCount: Int = 4096,
                maximumMatrixDimension: Int = 512, maximumAllocationBytes: UInt64 = 128 * 1024 * 1024,
                maximumAcceptedSteps: Int = 100000, maximumSolveAttempts: Int = 200000,
                maximumNewtonIterations: Int = 1000000, maximumSavedScalars: Int = ProfileSPICESettings.defaultMaximumSavedScalars, maximumBreakpoints: Int = 10000) {
        self.diodeInputProfile = diodeInputProfile
        self.maximumDiodeRetainedBytes = maximumDiodeRetainedBytes
        self.maximumDiodeTemporaryBytes = maximumDiodeTemporaryBytes
        self.maximumDiodeWorkUnits = maximumDiodeWorkUnits
        self.diodeAnalysisCapabilities = diodeAnalysisCapabilities
        self.defaultNominalTemperatureCelsius = defaultNominalTemperatureCelsius
        self.ambientTemperatureOverrideCelsius = ambientTemperatureOverrideCelsius
        self.nominalTemperatureOverrideCelsius = nominalTemperatureOverrideCelsius
        self.mosInputProfile = mosInputProfile; self.randomSeed = randomSeed
        self.maximumMOSRetainedBytes = maximumMOSRetainedBytes; self.maximumMOSTemporaryBytes = maximumMOSTemporaryBytes
        self.maximumMOSDiagnosticBytes = maximumMOSDiagnosticBytes; self.maximumMOSWorkUnits = maximumMOSWorkUnits
        self.analysisIndex = analysisIndex; self.supplies = supplies; self.conditionPolicy = conditionPolicy
        self.referenceTemperatureCelsius = referenceTemperatureCelsius; self.referenceSupplyVoltage = referenceSupplyVoltage
        self.defaultTemperatureCelsius = defaultTemperatureCelsius; self.maximumIncludeDepth = maximumIncludeDepth
        self.maximumElements = maximumElements; self.maximumSweepPoints = maximumSweepPoints; self.maximumPageByteCount = maximumPageByteCount
        self.maximumFrontendRetainedBytes = maximumFrontendRetainedBytes
        self.maximumTransformBytes = maximumTransformBytes; self.maximumLiveBytes = maximumLiveBytes
        self.maximumTemporaryBytes = maximumTemporaryBytes; self.maximumWorkUnits = maximumWorkUnits
        self.maximumHashedBytes = maximumHashedBytes; self.maximumDeviceCount = maximumDeviceCount
        self.maximumMatrixDimension = maximumMatrixDimension; self.maximumAllocationBytes = maximumAllocationBytes
        self.maximumAcceptedSteps = maximumAcceptedSteps; self.maximumSolveAttempts = maximumSolveAttempts
        self.maximumNewtonIterations = maximumNewtonIterations; self.maximumSavedScalars = maximumSavedScalars
        self.maximumBreakpoints = maximumBreakpoints
    }
    func operatingPolicy() throws -> SPICEOperatingConditionPolicy {
        switch conditionPolicy {
        case "recordActual":
            guard referenceTemperatureCelsius == nil, referenceSupplyVoltage == nil else { throw ProfileExecutionError.invalidRequest("recordActual reference") }
            return .recordActual
        case "requireExactReference":
            guard let temperature = referenceTemperatureCelsius, let supply = referenceSupplyVoltage else { throw ProfileExecutionError.invalidRequest("exact condition reference") }
            return .requireExactReference(temperatureCelsius: temperature, supplyVoltage: supply)
        default: throw ProfileExecutionError.unsupportedScope(conditionPolicy)
        }
    }
    func parser() -> ParserConfiguration { .init(maxIncludeDepth: maximumIncludeDepth, resolveIncludes: true, defaultTemperature: defaultTemperatureCelsius) }
    func resources() throws -> SPICESimulationResources {
        try .init(maximumLiveBytes: maximumLiveBytes, maximumTemporaryBytes: maximumTemporaryBytes,
                  maximumWorkUnits: maximumWorkUnits, maximumHashedBytes: maximumHashedBytes)
    }
    func limits() throws -> SPICESimulationPreparationLimits {
        guard let workUnits = Int(exactly: maximumWorkUnits) else { throw ProfileExecutionError.invalidRequest("numerical work limit overflow") }
        return .init(maximumElements: maximumElements, maximumTransformBytes: maximumTransformBytes, maximumSweepPoints: maximumSweepPoints,
              maximumPageByteCount: maximumPageByteCount, numerical: .init(maximumAcceptedSteps: maximumAcceptedSteps,
              maximumSolveAttempts: maximumSolveAttempts, maximumNewtonIterations: maximumNewtonIterations,
              maximumSavedScalars: maximumSavedScalars, maximumMatrixDimension: maximumMatrixDimension,
              maximumWorkUnits: workUnits, maximumBreakpoints: maximumBreakpoints))
    }
    func profile() throws -> MOSInputProfile {
        guard let result = MOSInputProfile(rawValue: mosInputProfile) else {
            throw ProfileExecutionError.invalidRequest("MOS input profile")
        }
        return result
    }
    func resolutionLimits() throws -> MOSResolutionLimits {
        try .init(maximumRetainedBytes: maximumFrontendRetainedBytes, maximumDiagnosticBytes: maximumMOSDiagnosticBytes,
            maximumScopeDepth: maximumIncludeDepth, maximumSymbols: maximumElements, maximumScopes: maximumElements,
            maximumInvocations: maximumElements, maximumInvocationBindings: maximumElements,
            maximumDeclarations: maximumElements, maximumPrograms: maximumElements, maximumBindings: maximumElements,
            maximumFunctions: maximumElements, maximumFunctionDepth: maximumIncludeDepth,
            maximumExpressionNodes: maximumElements, maximumExpressionDepth: maximumIncludeDepth,
            maximumCandidates: maximumElements, maximumCacheEntries: maximumElements,
            maximumEvaluationSteps: maximumWorkUnits)
    }
    func diodeProfile() throws -> DiodeInputProfile {
        switch diodeInputProfile {
        case "coreDiodeV1": return .coreDiodeV1
        case "genericDiodeV1": return .genericDiodeV1
        default: throw ProfileExecutionError.invalidRequest("diode input profile")
        }
    }
    func temperaturePolicy() throws -> NetlistTemperaturePolicy {
        let ambient = try TemperatureCelsius(defaultTemperatureCelsius).kelvin
        let nominal = try TemperatureCelsius(defaultNominalTemperatureCelsius).kelvin
        return .init(defaults: .init(ambient: ambient, nominal: nominal),
            ambientOverride: try ambientTemperatureOverrideCelsius.map { try TemperatureCelsius($0).kelvin },
            nominalOverride: try nominalTemperatureOverrideCelsius.map { try TemperatureCelsius($0).kelvin })
    }
    func nativeLimits(input: PreparedSPICESimulation) throws -> SPICENativeExecutionLimits {
        let configuration = input.configuration
        var capabilities: MOSAnalysisCapabilities = [.dc]
        if case .transient = configuration.analysis { capabilities.insert(.transient) }
        if configuration.options.bsim4NoisePreparationRequested { capabilities.insert(.noise) }
        let permittedDiodeAnalyses = DiodeAnalysisCapabilities(rawValue: diodeAnalysisCapabilities)
        var requiredDiodeAnalyses: DiodeAnalysisCapabilities = [.dc]
        if case .transient = configuration.analysis { requiredDiodeAnalyses.insert(.transient) }
        guard permittedDiodeAnalyses.subtracting(.all).isEmpty,
              permittedDiodeAnalyses.isSuperset(of: requiredDiodeAnalyses) else {
            throw ProfileExecutionError.invalidRequest("diode analysis capabilities")
        }
        return .init(maximumDeviceCount: maximumDeviceCount, maximumMatrixDimension: maximumMatrixDimension,
            maximumAllocationBytes: maximumAllocationBytes,
            mosPreparationLimits: try .init(maximumRetainedBytes: maximumMOSRetainedBytes,
                maximumTemporaryBytes: maximumMOSTemporaryBytes, maximumDiagnosticBytes: maximumMOSDiagnosticBytes,
                maximumWorkUnits: maximumMOSWorkUnits),
            mosPreparationConditions: try .init(ambientKelvin: configuration.temperatureCelsius + 273.15,
                nominalKelvin: configuration.nominalTemperatureCelsius + 273.15, analysisCapabilities: capabilities,
                maximumStressIterations: configuration.options.bsim4PreparationPolicy?.maximumStressIterations ?? 1),
            diodePreparationLimits: try .init(maximumRetainedBytes: maximumDiodeRetainedBytes,
                maximumTemporaryBytes: maximumDiodeTemporaryBytes, maximumWorkUnits: maximumDiodeWorkUnits),
            diodeAnalyses: permittedDiodeAnalyses)
    }
}
