public struct XcircuiteDependencyResolutionBudget:
    Codable,
    Sendable,
    Hashable
{
    public let maximumMountCount: UInt64
    public let maximumNodeCount: UInt64
    public let maximumEdgeCount: UInt64
    public let maximumArtifactPageByteCount: UInt64
    public let maximumArtifactTotalByteCount: UInt64
    public let maximumArtifactPageCount: UInt64
    public let maximumArtifactWorkUnitCount: UInt64
    public let maximumArtifactDurationNanoseconds: UInt64

    public init(
        maximumMountCount: UInt64 = 64,
        maximumNodeCount: UInt64 = 4_096,
        maximumEdgeCount: UInt64 = 16_384,
        maximumArtifactPageByteCount: UInt64 = 1_048_576,
        maximumArtifactTotalByteCount: UInt64 = 1_073_741_824,
        maximumArtifactPageCount: UInt64 = 4_096,
        maximumArtifactWorkUnitCount: UInt64 = 8_192,
        maximumArtifactDurationNanoseconds: UInt64 = 60_000_000_000
    ) throws(XcircuiteWorkspaceEditScopeError) {
        guard maximumMountCount > 0 else {
            throw .zeroResolutionBudget("maximumMountCount")
        }
        guard maximumNodeCount > 0 else {
            throw .zeroResolutionBudget("maximumNodeCount")
        }
        guard maximumEdgeCount > 0 else {
            throw .zeroResolutionBudget("maximumEdgeCount")
        }
        for (field, value) in [
            ("maximumArtifactPageByteCount", maximumArtifactPageByteCount),
            ("maximumArtifactTotalByteCount", maximumArtifactTotalByteCount),
            ("maximumArtifactPageCount", maximumArtifactPageCount),
            ("maximumArtifactWorkUnitCount", maximumArtifactWorkUnitCount),
            (
                "maximumArtifactDurationNanoseconds",
                maximumArtifactDurationNanoseconds
            ),
        ] where value == 0 {
            throw .zeroResolutionBudget(field)
        }
        guard maximumArtifactPageByteCount <= maximumArtifactTotalByteCount else {
            throw .invalidResolutionBudget(
                "maximumArtifactPageByteCount exceeds maximumArtifactTotalByteCount"
            )
        }
        self.maximumMountCount = maximumMountCount
        self.maximumNodeCount = maximumNodeCount
        self.maximumEdgeCount = maximumEdgeCount
        self.maximumArtifactPageByteCount = maximumArtifactPageByteCount
        self.maximumArtifactTotalByteCount = maximumArtifactTotalByteCount
        self.maximumArtifactPageCount = maximumArtifactPageCount
        self.maximumArtifactWorkUnitCount = maximumArtifactWorkUnitCount
        self.maximumArtifactDurationNanoseconds = maximumArtifactDurationNanoseconds
    }
}
