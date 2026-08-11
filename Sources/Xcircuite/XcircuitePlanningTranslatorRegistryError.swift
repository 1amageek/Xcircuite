public enum XcircuitePlanningTranslatorRegistryError: Error, Sendable, Hashable {
    case emptySource
    case duplicateSource(XcircuitePlanningProblemSource)
    case unsupportedSource(XcircuitePlanningProblemSource)
}
