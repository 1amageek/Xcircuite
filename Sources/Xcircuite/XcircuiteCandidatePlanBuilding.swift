public protocol XcircuiteCandidatePlanBuilding: Sendable {
    func build(
        _ request: XcircuiteRegisteredCandidatePlanBuildRequest
    ) throws -> XcircuiteCandidatePlan
}
