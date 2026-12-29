public struct XcircuitePlatformCapabilityDiagnostic: Codable, Sendable, Hashable {
    public var severity: String
    public var code: String
    public var message: String
    public var milestoneID: String?
    /// The requirement, evidence, lineage or corpus identifier that the diagnostic describes.
    public var subject: String?

    public init(
        severity: String,
        code: String,
        message: String,
        milestoneID: String? = nil,
        subject: String? = nil
    ) {
        self.severity = severity
        self.code = code
        self.message = message
        self.milestoneID = milestoneID
        self.subject = subject
    }
}
