public struct TimingSTALibraryInput: Sendable, Hashable, Codable {
    public var input: XcircuiteFlowInputReference
    public var cornerIDs: [String]

    public init(input: XcircuiteFlowInputReference, cornerIDs: [String]) {
        self.input = input
        self.cornerIDs = cornerIDs
    }
}
