public struct XcircuiteOperationKey: Codable, Sendable, Hashable, Comparable {
    public let domainID: String
    public let operationID: String

    public init(domainID: String, operationID: String) {
        self.domainID = domainID
        self.operationID = operationID
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.domainID != rhs.domainID { return lhs.domainID < rhs.domainID }
        return lhs.operationID < rhs.operationID
    }
}
