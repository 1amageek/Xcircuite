import CoreSpice
import CoreSpiceIO

extension ProfileExecutionFailureClassifier {
    func analysis(_ error: AnalysisError) -> Cause {
        switch error {
        case .convergenceFailure(let iterations, let residual): Cause("SPICE_NON_CONVERGENCE", ["iterations": String(iterations), "residualNorm": String(residual)])
        case .nonFiniteSolution(let iteration, let index, let value): Cause("SPICE_NONFINITE_SOLUTION", ["iteration": String(iteration), "variableIndex": String(index), "value": String(value)])
        case .nonFiniteResidual(let iteration, let index, let value): Cause("SPICE_NONFINITE_RESIDUAL", ["iteration": String(iteration), "variableIndex": String(index), "value": String(value)])
        case .unsupportedPoleZeroDevice(let instance, let reason):
            Cause("SPICE_UNSUPPORTED_POLE_ZERO_DEVICE", ["instance": instance, "reason": reason])
        case .singularMatrix: Cause("SPICE_SINGULAR_MATRIX")
        case .cancelled: Cause("SPICE_ANALYSIS_CANCELLED")
        case .invalidConfiguration(let reason): Cause("SPICE_INVALID_ANALYSIS_CONFIGURATION", ["reason": reason])
        case .timestepTooSmall(let value): Cause("SPICE_TIMESTEP_TOO_SMALL", ["timestep": String(value)])
        case .internalError(let reason): Cause("SPICE_ANALYSIS_INTERNAL_ERROR", ["reason": reason])
        case .requiresFreshMOSResolution(let instance): Cause("SPICE_FRESH_MOS_RESOLUTION_REQUIRED", ["instance": instance])
        }
    }

    func transient(_ error: TransientExecutionError) -> Cause {
        switch error {
        case .unknownErrorControlVariable(let variable):
            switch variable {
            case .nodeVoltage(let node): Cause("SPICE_UNKNOWN_ERROR_CONTROL_VARIABLE", ["node": String(node.id)])
            case .branchCurrent(let branch): Cause("SPICE_UNKNOWN_ERROR_CONTROL_VARIABLE", ["branch": String(branch.id)])
            }
        case .missingExecutionLimits: Cause("SPICE_EXECUTION_LIMITS_MISSING")
        case .invalidLimit(let name, let value): Cause("SPICE_INVALID_EXECUTION_LIMIT", ["name": name, "value": String(value)])
        case .limitExceeded(let resource, let limit, let requested): Cause("SPICE_EXECUTION_LIMIT_EXCEEDED", ["resource": resource, "limit": String(limit), "requested": String(requested)])
        case .arithmeticOverflow(let operation): Cause("SPICE_EXECUTION_OVERFLOW", ["operation": operation])
        case .invalidTimeStep(let value): Cause("SPICE_INVALID_TIMESTEP", ["timestep": String(value)])
        case .nonProgressingTime(let time, let step): Cause("SPICE_NONPROGRESSING_TIME", ["time": String(time), "timestep": String(step)])
        case .nonFiniteLTE(let value): Cause("SPICE_NONFINITE_LTE", ["value": String(value)])
        }
    }

    func nodeVoltage(_ error: SPICENodeVoltageResolutionError) -> [Cause] {
        switch error {
        case .compiledIdentityMismatch: return [Cause("SPICE_NODE_VOLTAGE_COMPILED_IDENTITY_MISMATCH")]
        case .unknownNode(let name): return [Cause("SPICE_NODE_UNKNOWN", ["nodeName": name])]
        case .nonfiniteValue(let name, let value): return [Cause("SPICE_NODE_VOLTAGE_NONFINITE", ["nodeName": name, "value": String(value)])]
        case .nonzeroGround: return [Cause("SPICE_NONZERO_GROUND")]
        case .evaluation(let name, let cause): return [Cause("SPICE_NODE_VOLTAGE_EVALUATION_FAILED", ["nodeName": name])] + causes(cause)
        case .boundedUnknownNode(let index): return [Cause("SPICE_NODE_UNKNOWN", ["assignmentIndex": String(index)])]
        case .boundedNonfiniteValue(let index): return [Cause("SPICE_NODE_VOLTAGE_NONFINITE", ["assignmentIndex": String(index)])]
        case .ambiguousBinding(let index): return [Cause("SPICE_NODE_BINDING_AMBIGUOUS", ["assignmentIndex": String(index)])]
        case .ambiguousCircuitName(let index): return [Cause("SPICE_CIRCUIT_NAME_AMBIGUOUS", ["assignmentIndex": String(index)])]
        case .unsupportedCapability(let capability):
            let name: String
            switch capability {
            case .nonliteralExpression: name = "nonliteralExpression"
            case .unicodeNodeName: name = "unicodeNodeName"
            case .nonscalarValue: name = "nonscalarValue"
            }
            return [Cause("SPICE_NODE_VOLTAGE_UNSUPPORTED", ["capability": name])]
        case .resource(let cause): return nested("SPICE_NODE_VOLTAGE_RESOURCE_FAILED", cause)
        }
    }
}
