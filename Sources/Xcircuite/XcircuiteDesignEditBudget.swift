public struct XcircuiteDesignEditBudget: Codable, Sendable, Hashable {
    public let maximumPayloadByteCount: UInt64
    public let maximumPrimitiveMutationCount: UInt64
    public let maximumValidationWorkUnitCount: UInt64

    public init(
        maximumPayloadByteCount: UInt64,
        maximumPrimitiveMutationCount: UInt64,
        maximumValidationWorkUnitCount: UInt64
    ) throws {
        guard maximumPayloadByteCount > 0 else {
            throw XcircuiteDesignEditScopeError.zeroPayloadByteBudget
        }
        guard maximumPrimitiveMutationCount > 0 else {
            throw XcircuiteDesignEditScopeError.zeroPrimitiveMutationBudget
        }
        guard maximumValidationWorkUnitCount > 0 else {
            throw XcircuiteDesignEditScopeError.zeroValidationWorkUnitBudget
        }
        self.maximumPayloadByteCount = maximumPayloadByteCount
        self.maximumPrimitiveMutationCount = maximumPrimitiveMutationCount
        self.maximumValidationWorkUnitCount = maximumValidationWorkUnitCount
    }
}
