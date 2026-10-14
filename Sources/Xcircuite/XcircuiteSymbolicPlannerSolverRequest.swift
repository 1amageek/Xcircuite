public struct XcircuiteSymbolicPlannerSolverRequest: Codable, Sendable, Hashable {
    public static let defaultMaximumOutputByteCount: UInt64 = 64 * 1_024 * 1_024
    public static let defaultCleanupTimeoutSeconds: Double = 2
    public var resolvedMaximumOutputByteCount: UInt64 { maximumOutputByteCount ?? Self.defaultMaximumOutputByteCount }
    public var resolvedCleanupTimeoutSeconds: Double { cleanupTimeoutSeconds ?? Self.defaultCleanupTimeoutSeconds }

    public var runID: String
    public var executablePath: String
    public var arguments: [String]
    public var timeoutSeconds: Double
    public var maximumOutputByteCount: UInt64?
    public var cleanupTimeoutSeconds: Double?
    public var domainArtifactID: String?
    public var domainPath: String?
    public var problemArtifactID: String?
    public var problemPath: String?
    public var pddlExportArtifactID: String?
    public var pddlExportPath: String?
    public var workingDirectoryPath: String?
    public var solverPlanOutputPath: String?
    public var importCandidatePlan: Bool

    public init(
        runID: String,
        executablePath: String,
        arguments: [String] = [],
        timeoutSeconds: Double = 300,
        maximumOutputByteCount: UInt64? = nil,
        cleanupTimeoutSeconds: Double? = nil,
        domainArtifactID: String? = nil,
        domainPath: String? = nil,
        problemArtifactID: String? = nil,
        problemPath: String? = nil,
        pddlExportArtifactID: String? = nil,
        pddlExportPath: String? = nil,
        workingDirectoryPath: String? = nil,
        solverPlanOutputPath: String? = nil,
        importCandidatePlan: Bool = true
    ) {
        self.runID = runID
        self.executablePath = executablePath
        self.arguments = arguments.isEmpty ? ["{domain}", "{problem}"] : arguments
        self.timeoutSeconds = timeoutSeconds
        self.maximumOutputByteCount = maximumOutputByteCount
        self.cleanupTimeoutSeconds = cleanupTimeoutSeconds
        self.domainArtifactID = domainArtifactID
        self.domainPath = domainPath
        self.problemArtifactID = problemArtifactID
        self.problemPath = problemPath
        self.pddlExportArtifactID = pddlExportArtifactID
        self.pddlExportPath = pddlExportPath
        self.workingDirectoryPath = workingDirectoryPath
        self.solverPlanOutputPath = solverPlanOutputPath
        self.importCandidatePlan = importCandidatePlan
    }
}
