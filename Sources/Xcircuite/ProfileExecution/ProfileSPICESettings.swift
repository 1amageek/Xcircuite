import CoreSpice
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
    public init(mosInputProfile: String = "pinnedNgspiceNormalV1", randomSeed: UInt64 = 0,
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
    func nativeLimits(input: PreparedSPICESimulation) throws -> SPICENativeExecutionLimits {
        let configuration = input.configuration
        var capabilities: MOSAnalysisCapabilities = [.dc]
        if case .transient = configuration.analysis { capabilities.insert(.transient) }
        if configuration.options.bsim4NoisePreparationRequested { capabilities.insert(.noise) }
        return .init(maximumDeviceCount: maximumDeviceCount, maximumMatrixDimension: maximumMatrixDimension,
            maximumAllocationBytes: maximumAllocationBytes,
            mosPreparationLimits: try .init(maximumRetainedBytes: maximumMOSRetainedBytes,
                maximumTemporaryBytes: maximumMOSTemporaryBytes, maximumDiagnosticBytes: maximumMOSDiagnosticBytes,
                maximumWorkUnits: maximumMOSWorkUnits),
            mosPreparationConditions: try .init(ambientKelvin: configuration.temperatureCelsius + 273.15,
                nominalKelvin: configuration.nominalTemperatureCelsius + 273.15, analysisCapabilities: capabilities,
                maximumStressIterations: configuration.options.bsim4PreparationPolicy?.maximumStressIterations ?? 1))
    }
}
