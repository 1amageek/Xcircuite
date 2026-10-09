public enum XcircuiteSPICENumericParameterPatchError:
    Error,
    Sendable,
    Hashable
{
    case emptyAssignmentSet
    case invalidUTF8
    case missingExactTarget(assignmentName: String)
    case emptyInstanceName(assignmentName: String)
    case emptyParameterName(assignmentName: String)
    case nonFiniteValue(assignmentName: String)
    case duplicateTarget(instance: String, parameter: String)
    case sourceParseFailed(String)
    case instanceNotFound(String)
    case parameterNotFound(instance: String, parameter: String)
    case ambiguousPassivePrimaryValue(instance: String, parameter: String)
}
