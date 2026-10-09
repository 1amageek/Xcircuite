import PDKProfileAdmission

extension ProfileExecutionFailureClassifier {
    func admission(_ error: PDKProfileAdmissionError) -> [Cause] {
        switch error.underlyingReason {
        case .retained(let owner): return admission(owner.underlyingReason)
        case .resource(let cause): return nested("PDK_ADMISSION_RESOURCE_FAILED", cause)
        case .source(let cause): return nested("PDK_ADMISSION_SOURCE_FAILED", cause)
        case .definition(let cause): return nested("PDK_DEFINITION_FAILED", cause)
        case .manifest(let cause): return nested("PDK_MANIFEST_FAILED", cause)
        case .selection(let cause): return nested("PDK_SELECTION_FAILED", cause)
        case .inspection(let cause): return nested("PDK_INSPECTION_FAILED", cause)
        case .missingBinding: return [Cause("PDK_BINDING_MISSING")]
        case .ambiguousAvailability: return [Cause("PDK_AVAILABILITY_AMBIGUOUS")]
        case .policyMismatch: return [Cause("PDK_POLICY_MISMATCH")]
        case .missingDependency: return [Cause("PDK_DEPENDENCY_MISSING")]
        case .ambiguousDependency: return [Cause("PDK_DEPENDENCY_AMBIGUOUS")]
        case .dependencyDrift: return [Cause("PDK_DEPENDENCY_DRIFT")]
        case .contextualCycle: return [Cause("PDK_CONTEXTUAL_CYCLE")]
        case .providerIdentity: return [Cause("PDK_PROVIDER_IDENTITY_MISMATCH")]
        case .missingCoverage: return [Cause("PDK_COVERAGE_MISSING")]
        case .unsupportedSemantics: return [Cause("PDK_SEMANTICS_UNSUPPORTED")]
        case .mappingMismatch: return [Cause("PDK_MAPPING_MISMATCH")]
        case .pvtMismatch: return [Cause("PDK_PVT_MISMATCH")]
        }
    }
}
