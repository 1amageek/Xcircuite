public struct XcircuitePlanningTranslatorRegistry: Sendable {
    public let sources: [XcircuitePlanningProblemSource]
    private let translators: [
        XcircuitePlanningProblemSource: any XcircuitePlanningProblemTranslating
    ]

    public init(
        translators: [any XcircuitePlanningProblemTranslating]
    ) throws {
        var bySource: [
            XcircuitePlanningProblemSource: any XcircuitePlanningProblemTranslating
        ] = [:]
        for translator in translators {
            guard !translator.source.rawValue.isEmpty else {
                throw XcircuitePlanningTranslatorRegistryError.emptySource
            }
            guard bySource.updateValue(translator, forKey: translator.source) == nil else {
                throw XcircuitePlanningTranslatorRegistryError.duplicateSource(
                    translator.source
                )
            }
        }
        self.sources = bySource.keys.sorted()
        self.translators = bySource
    }

    public func translator(
        for source: XcircuitePlanningProblemSource
    ) throws -> any XcircuitePlanningProblemTranslating {
        guard let translator = translators[source] else {
            throw XcircuitePlanningTranslatorRegistryError.unsupportedSource(source)
        }
        return translator
    }
}
