import CoreSpiceIO
import CoreSpiceEvaluationContracts

extension ProfileExecutionFailureClassifier {
    func mosPreparation(_ error: MOSPreparationFailure) -> Cause {
        switch error {
        case .unsupportedInstanceParameter(let name): Cause("MOS_PREPARATION_UNSUPPORTED_INSTANCE_PARAMETER", ["parameter": name])
        case .invalidParameter(let name): Cause("MOS_PREPARATION_INVALID_PARAMETER", ["parameter": name])
        case .invalidConditions: Cause("MOS_PREPARATION_INVALID_CONDITIONS")
        case .invalidLimits: Cause("MOS_PREPARATION_INVALID_LIMITS")
        case .invalidTopology: Cause("MOS_PREPARATION_INVALID_TOPOLOGY")
        case .invalidImplementationIdentity: Cause("MOS_PREPARATION_INVALID_IMPLEMENTATION_IDENTITY")
        case .invalidReceipt: Cause("MOS_PREPARATION_INVALID_RECEIPT")
        case .capacityExceeded: Cause("MOS_PREPARATION_CAPACITY_EXCEEDED")
        case .workLimitExceeded: Cause("MOS_PREPARATION_WORK_LIMIT_EXCEEDED")
        case .arithmeticOverflow: Cause("MOS_PREPARATION_ARITHMETIC_OVERFLOW")
        case .cancelled: Cause("MOS_PREPARATION_CANCELLED")
        case .kernelRejected(let reason): Cause("MOS_PREPARATION_KERNEL_REJECTED", ["reason": reason])
        }
    }

    func mosBinding(_ error: MOSBindingFailure) -> Cause {
        switch error {
        case .missingPreparedReceipt: Cause("MOS_BINDING_PREPARED_RECEIPT_MISSING")
        case .identityMismatch: Cause("MOS_BINDING_IDENTITY_MISMATCH")
        case .conditionsMismatch: Cause("MOS_BINDING_CONDITIONS_MISMATCH")
        case .topologyMismatch: Cause("MOS_BINDING_TOPOLOGY_MISMATCH")
        case .invalidMatrixMapping: Cause("MOS_BINDING_INVALID_MATRIX_MAPPING")
        case .terminalInitialConditionsConflict: Cause("MOS_BINDING_TERMINAL_INITIAL_CONDITIONS_CONFLICT")
        case .cancelled: Cause("MOS_BINDING_CANCELLED")
        }
    }

    func mosResolution(_ error: MOSResolutionFailure) -> [Cause] {
        let cause: Cause
        switch error {
        case .invalidLimits: cause = Cause("MOS_RESOLUTION_INVALID_LIMITS")
        case .limitExceeded(let work): cause = Cause("MOS_RESOLUTION_LIMIT_EXCEEDED", ["resource": work.rawValue])
        case .cancelled: cause = Cause("MOS_RESOLUTION_CANCELLED")
        case .arithmeticOverflow: cause = Cause("MOS_RESOLUTION_ARITHMETIC_OVERFLOW")
        case .invalidIdentifier(let identifier): cause = Cause("MOS_RESOLUTION_INVALID_IDENTIFIER", ["identifier": identifier])
        case .invalidReference(let table, let index): cause = Cause("MOS_RESOLUTION_INVALID_REFERENCE", ["table": table, "index": String(index)])
        case .invalidScope: cause = Cause("MOS_RESOLUTION_INVALID_SCOPE")
        case .invalidInvocation(let invocation): cause = Cause("MOS_RESOLUTION_INVALID_INVOCATION", ["invocation": String(invocation)])
        case .duplicateInvocation(let invocation): cause = Cause("MOS_RESOLUTION_DUPLICATE_INVOCATION", ["invocation": String(invocation)])
        case .conditionCycle(let condition):
            cause = Cause("MOS_RESOLUTION_CONDITION_CYCLE", ["condition": conditionName(condition)])
        case .invalidTemperature(let condition, let failure):
            return [Cause("MOS_RESOLUTION_INVALID_TEMPERATURE", ["condition": conditionName(condition)]), temperature(failure)]
        case .environmentUnavailable: cause = Cause("MOS_RESOLUTION_ENVIRONMENT_UNAVAILABLE")
        case .reservedParameter(let symbol):
            cause = Cause("MOS_RESOLUTION_RESERVED_PARAMETER", ["symbol": String(symbol.rawValue)])
        case .unsupportedScalarVariable(let symbol):
            cause = Cause("MOS_RESOLUTION_UNSUPPORTED_SCALAR_VARIABLE", ["symbol": String(symbol.rawValue)])
        case .conditionMismatch: cause = Cause("MOS_RESOLUTION_CONDITION_MISMATCH")
        case .duplicateParameter(let symbol): cause = Cause("MOS_RESOLUTION_DUPLICATE_PARAMETER", ["symbol": String(symbol.rawValue)])
        case .undefinedParameter(let symbol): cause = Cause("MOS_RESOLUTION_UNDEFINED_PARAMETER", ["symbol": String(symbol.rawValue)])
        case .circularBinding(let binding): cause = Cause("MOS_RESOLUTION_CIRCULAR_BINDING", ["binding": String(binding.rawValue)])
        case .circularInvocationBinding(let invocation, let symbol): cause = Cause("MOS_RESOLUTION_CIRCULAR_INVOCATION_BINDING", ["invocation": String(invocation), "symbol": String(symbol.rawValue)])
        case .recursiveFunction(let function): cause = Cause("MOS_RESOLUTION_RECURSIVE_FUNCTION", ["function": String(function.rawValue)])
        case .invalidFunctionArity(let symbol): cause = Cause("MOS_RESOLUTION_INVALID_FUNCTION_ARITY", ["symbol": String(symbol.rawValue)])
        case .unsupportedFunction(let symbol): cause = Cause("MOS_RESOLUTION_UNSUPPORTED_FUNCTION", ["symbol": String(symbol.rawValue)])
        case .invalidFunctionDomain(let symbol): cause = Cause("MOS_RESOLUTION_INVALID_FUNCTION_DOMAIN", ["symbol": String(symbol.rawValue)])
        case .invalidArithmetic: cause = Cause("MOS_RESOLUTION_INVALID_ARITHMETIC")
        case .nonFiniteExpression: cause = Cause("MOS_RESOLUTION_NONFINITE_EXPRESSION")
        case .invalidGeometry(let name): cause = Cause("MOS_RESOLUTION_INVALID_GEOMETRY", ["parameter": name])
        case .nonFiniteValue(let symbol): cause = Cause("MOS_RESOLUTION_NONFINITE_VALUE", ["symbol": String(symbol.rawValue)])
        case .invalidRequest: cause = Cause("MOS_RESOLUTION_INVALID_REQUEST")
        case .missingModel(let symbol): cause = Cause("MOS_RESOLUTION_MODEL_MISSING", ["symbol": String(symbol.rawValue)])
        case .duplicateModel(let symbol): cause = Cause("MOS_RESOLUTION_DUPLICATE_MODEL", ["symbol": String(symbol.rawValue)])
        case .ambiguousModel(let symbol): cause = Cause("MOS_RESOLUTION_AMBIGUOUS_MODEL", ["symbol": String(symbol.rawValue)])
        case .noMatchingBin(let symbol): cause = Cause("MOS_RESOLUTION_NO_MATCHING_BIN", ["symbol": String(symbol.rawValue)])
        case .invalidBin(let declaration): cause = Cause("MOS_RESOLUTION_INVALID_BIN", ["declaration": String(declaration.rawValue)])
        case .osdiBindingRequired(let level, let version, let source):
            var details = ["level": String(level), "version": version ?? "absent"]
            details["path"] = source.path
            details["line"] = source.line.map(String.init)
            cause = Cause("MOS_OSDI_BINDING_REQUIRED", details)
        case .schema(let failure): return [Cause("MOS_RESOLUTION_SCHEMA_FAILED"), mosSchema(failure)]
        case .invalidResolvedInstance: cause = Cause("MOS_RESOLUTION_INVALID_RESOLVED_INSTANCE")
        case .poisonedSession: cause = Cause("MOS_RESOLUTION_POISONED_SESSION")
        }
        return [cause]
    }

    private func conditionName(_ condition: EvaluationCondition) -> String {
        switch condition {
        case .ambient: "ambient"
        case .nominal: "nominal"
        }
    }

    private func mosSchema(_ error: MOSSchemaFailure) -> Cause {
        switch error {
        case .osdiBindingRequired(let level, let version):
            Cause("MOS_OSDI_BINDING_REQUIRED", ["level": String(level), "version": version ?? "absent"])
        case .unsupportedRelease(let level, let version):
            Cause("MOS_SCHEMA_UNSUPPORTED_RELEASE", ["level": String(level), "version": version ?? "absent"])
        case .unknownParameter(let name, let role, let release):
            Cause("MOS_SCHEMA_UNKNOWN_PARAMETER", ["parameter": name,
                "role": role == .model ? "model" : "instance", "release": release.rawValue])
        case .invalidValue(let name): Cause("MOS_SCHEMA_INVALID_VALUE", ["parameter": name])
        }
    }
}
