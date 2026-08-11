import Foundation

public struct XcircuiteSPICENumericParameterPatchResult:
    Sendable,
    Hashable
{
    public let content: Data
    public let edits: [XcircuiteNetlistParameterEdit]

    public init(
        content: Data,
        edits: [XcircuiteNetlistParameterEdit]
    ) {
        self.content = content
        self.edits = edits
    }
}
