public protocol XcircuiteAgentLoopLineageAssembling: Sendable {
    func assembleAndPersist(
        _ input: XcircuiteAgentLoopLineageAssemblyInput
    ) async throws(XcircuiteAgentLoopLineageAssemblyError)
        -> XcircuiteAgentLoopLineageAssemblyResult
}
