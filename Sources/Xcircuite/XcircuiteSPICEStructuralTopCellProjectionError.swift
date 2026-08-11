public enum XcircuiteSPICEStructuralTopCellProjectionError:
    Error,
    Sendable,
    Hashable
{
    case invalidUTF8
    case emptyTopCell
    case sourceParseFailed(String)
    case ambiguousTopCell(String)
    case topCellConflictsWithTopLevelComponents(String)
    case missingStructuralCircuit(String)
}
