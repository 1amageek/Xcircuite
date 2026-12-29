public enum XcircuiteSPICENumericParameterPatchError:
    Error,
    Sendable,
    Hashable
{
    case emptyAssignmentSet
    case invalidUTF8
    case emptyInstanceName
    case emptyParameterName(instance: String)
    case nonFiniteValue(instance: String, parameter: String)
    case duplicateTarget(instance: String, parameter: String)
    case sourceParseFailed(String)
    case instanceNotFound(String)
    case parameterNotFound(instance: String, parameter: String)
    case ambiguousPassivePrimaryValue(instance: String, parameter: String)
}
