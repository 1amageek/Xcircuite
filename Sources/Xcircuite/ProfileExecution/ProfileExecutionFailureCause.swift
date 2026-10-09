public struct ProfileExecutionFailureCause: Sendable, Equatable, Codable {
    public let code: String
    public let context: [String: String]

    init(_ code: String, _ context: [String: String] = [:]) {
        self.code = code
        self.context = context
    }
}
