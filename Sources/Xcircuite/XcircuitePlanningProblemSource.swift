public struct XcircuitePlanningProblemSource:
    RawRepresentable,
    Codable,
    Sendable,
    Hashable,
    Comparable
{
    public static let drcSummary = Self(rawValue: "drc-summary")
    public static let lvsSummary = Self(rawValue: "lvs-summary")
    public static let pexSummary = Self(rawValue: "pex-summary")
    public static let initialDesignIntent = Self(rawValue: "initial-design-intent")
    public static let simulationDiagnostic = Self(rawValue: "simulation-diagnostic")
    public static let logicDiagnostic = Self(rawValue: "logic-diagnostic")
    public static let rtlDiagnostic = Self(rawValue: "rtl-diagnostic")
    public static let dftDiagnostic = Self(rawValue: "dft-diagnostic")
    public static let physicalDiagnostic = Self(rawValue: "physical-diagnostic")
    public static let timingDiagnostic = Self(rawValue: "timing-diagnostic")
    public static let electricalDiagnostic = Self(rawValue: "electrical-diagnostic")
    public static let releaseDiagnostic = Self(rawValue: "release-diagnostic")

    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
