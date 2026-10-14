import CoreSpice
import CoreSpiceIO
import CoreSpiceDiodeContracts
import CoreSpiceEvaluationContracts

extension ProfileExecutionFailureClassifier {
    func diodeResolution(_ error: DiodeResolutionFailure) -> [Cause] {
        var context = ["truncated": String(error.isTruncated), "modelAssignment": String(error.modelAssignment)]
        if let value = error.instance { context["instance"] = value }
        if let value = error.scope { context["scope"] = String(value) }
        if let value = error.invocation { context["invocation"] = String(value) }
        if let value = error.assignmentIndex { context["assignmentIndex"] = String(value) }
        if let value = error.componentIndex { context["componentIndex"] = String(value) }
        let code: String
        switch error.cause {
        case .profileRequired: code = "DIODE_RESOLUTION_PROFILE_REQUIRED"
        case .undefinedModel: code = "DIODE_RESOLUTION_MODEL_MISSING"
        case .duplicateModel: code = "DIODE_RESOLUTION_DUPLICATE_MODEL"
        case .wrongModelType: code = "DIODE_RESOLUTION_WRONG_MODEL_TYPE"
        case .missingOccurrenceEvidence: code = "DIODE_RESOLUTION_OCCURRENCE_EVIDENCE_MISSING"
        case .inconsistentProjection: code = "DIODE_RESOLUTION_INCONSISTENT_PROJECTION"
        case .nonScalarAssignment: code = "DIODE_RESOLUTION_NONSCALAR_ASSIGNMENT"
        case .duplicateSelector: code = "DIODE_RESOLUTION_DUPLICATE_SELECTOR"
        case .implicitMultiplicity: code = "DIODE_RESOLUTION_IMPLICIT_MULTIPLICITY"
        case .invalidPorts: code = "DIODE_RESOLUTION_INVALID_PORTS"
        case .schema(let cause): return [Cause("DIODE_RESOLUTION_SCHEMA_FAILED", context)] + diodeSchema(cause)
        case .evaluation(let cause): return [Cause("DIODE_RESOLUTION_EVALUATION_FAILED", context)] + mosResolution(cause)
        }
        return [Cause(code, context)]
    }

    func diodePreparation(_ error: DiodePreparationFailure) -> [Cause] {
        switch error {
        case .schema(let cause): [Cause("DIODE_PREPARATION_SCHEMA_FAILED")] + diodeSchema(cause)
        case .invalidConditions: [Cause("DIODE_PREPARATION_INVALID_CONDITIONS")]
        case .invalidLimits: [Cause("DIODE_PREPARATION_INVALID_LIMITS")]
        case .invalidEffectiveValue(let parameter): [Cause("DIODE_PREPARATION_INVALID_EFFECTIVE_VALUE", ["parameter": String(parameter.rawValue)])]
        case .capacityExceeded: [Cause("DIODE_PREPARATION_CAPACITY_EXCEEDED")]
        case .workLimitExceeded: [Cause("DIODE_PREPARATION_WORK_LIMIT_EXCEEDED")]
        case .cancelled: [Cause("DIODE_PREPARATION_CANCELLED")]
        case .missingPreparedReceipt: [Cause("DIODE_PREPARED_RECEIPT_MISSING")]
        case .identityMismatch: [Cause("DIODE_IDENTITY_MISMATCH")]
        case .conditionsMismatch: [Cause("DIODE_CONDITIONS_MISMATCH")]
        case .topologyMismatch: [Cause("DIODE_TOPOLOGY_MISMATCH")]
        case .invalidMatrixMapping: [Cause("DIODE_INVALID_MATRIX_MAPPING")]
        case .unsupportedAnalysis: [Cause("DIODE_UNSUPPORTED_ANALYSIS")]
        case .nonfiniteEvaluation: [Cause("DIODE_NONFINITE_EVALUATION")]
        }
    }

    func diodeSchema(_ error: DiodeSchemaFailure) -> [Cause] {
        switch error {
        case .invalidSelector: [Cause("DIODE_SCHEMA_INVALID_SELECTOR")]
        case .unsupportedLevel(let level): [Cause("DIODE_SCHEMA_UNSUPPORTED_LEVEL", ["level": String(level)])]
        case .unsupportedVersionSelector: [Cause("DIODE_SCHEMA_UNSUPPORTED_VERSION_SELECTOR")]
        case .schemaUnavailable(let law): [Cause("DIODE_SCHEMA_UNAVAILABLE", ["law": String(law.rawValue)])]
        case .unknownParameter(let name, let role): [Cause("DIODE_SCHEMA_UNKNOWN_PARAMETER", ["parameter": name, "role": diodeRole(role)])]
        case .unsupportedParameter(let name, let role): [Cause("DIODE_SCHEMA_UNSUPPORTED_PARAMETER", ["parameter": name, "role": diodeRole(role)])]
        case .wrongRole(let name, let role): [Cause("DIODE_SCHEMA_WRONG_ROLE", ["parameter": name, "requestedRole": diodeRole(role)])]
        case .duplicateParameter(let parameter): [Cause("DIODE_SCHEMA_DUPLICATE_PARAMETER", diodeParameter(parameter))]
        case .invalidParameterName: [Cause("DIODE_SCHEMA_INVALID_PARAMETER_NAME")]
        case .invalidValue(let parameter): [Cause("DIODE_SCHEMA_INVALID_VALUE", diodeParameter(parameter))]
        case .temperature(let parameter, let cause): [Cause("DIODE_SCHEMA_TEMPERATURE_FAILED", diodeParameter(parameter)), temperature(cause)]
        case .environmentMismatch: [Cause("DIODE_SCHEMA_ENVIRONMENT_MISMATCH")]
        case .conflictingTemperatures: [Cause("DIODE_SCHEMA_CONFLICTING_TEMPERATURES")]
        case .invalidScale: [Cause("DIODE_SCHEMA_INVALID_SCALE")]
        case .normalizationOverflow: [Cause("DIODE_SCHEMA_NORMALIZATION_OVERFLOW")]
        case .normalizationUnderflow: [Cause("DIODE_SCHEMA_NORMALIZATION_UNDERFLOW")]
        case .invalidLimits: [Cause("DIODE_SCHEMA_INVALID_LIMITS")]
        case .assignmentLimit: [Cause("DIODE_SCHEMA_ASSIGNMENT_LIMIT")]
        case .unsupportedFeature(let feature): [Cause("DIODE_SCHEMA_UNSUPPORTED_FEATURE", ["feature": String(feature.rawValue)])]
        }
    }

    func temperature(_ error: TemperatureFailure) -> Cause {
        switch error {
        case .nonFinite: Cause("SPICE_TEMPERATURE_NONFINITE")
        case .absoluteZeroOrBelow: Cause("SPICE_TEMPERATURE_ABSOLUTE_ZERO_OR_BELOW")
        case .conversionNotRepresentable: Cause("SPICE_TEMPERATURE_CONVERSION_NOT_REPRESENTABLE")
        case .unsupportedIdentityVersion(let version): Cause("SPICE_TEMPERATURE_UNSUPPORTED_IDENTITY_VERSION", ["version": String(version)])
        }
    }

    func operatingConditions(_ error: OperatingConditionsError) -> Cause {
        switch error {
        case .evaluationEnvironmentMismatch(let expected, let ambient, let nominal):
            Cause("SPICE_EVALUATION_ENVIRONMENT_MISMATCH", ["expectedAmbientKelvinBits": String(expected.ambientKelvinBits),
                "expectedNominalKelvinBits": String(expected.nominalKelvinBits),
                "actualAmbientKelvinBits": String(ambient), "actualNominalKelvinBits": String(nominal)])
        case .invalidNominalTemperatureKelvin(let value): Cause("SPICE_INVALID_NOMINAL_TEMPERATURE_KELVIN", ["value": String(value)])
        case .invalidTemperatureKelvin(let value): Cause("SPICE_INVALID_TEMPERATURE_KELVIN", ["value": String(value)])
        case .invalidTemperatureCelsius(let value): Cause("SPICE_INVALID_TEMPERATURE_CELSIUS", ["value": String(value)])
        }
    }

    private func diodeRole(_ role: DiodeParameterRole) -> String { role == .model ? "model" : "instance" }
    private func diodeParameter(_ parameter: DiodeParameterID) -> [String: String] {
        switch parameter {
        case .model(let value): ["role": "model", "parameter": String(value.rawValue)]
        case .instance(let value): ["role": "instance", "parameter": String(value.rawValue)]
        }
    }
}
