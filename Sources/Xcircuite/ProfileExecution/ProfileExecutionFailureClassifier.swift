import CoreSpice
import CoreSpiceIO
import CoreSpiceDiodeContracts
import CoreSpiceEvaluationContracts
import Foundation
import PDKCore
import PDKProfileAdmission
import STAEngine
import TimingCore

/// Case matching supplies stable codes; human descriptions are never parsed.
struct ProfileExecutionFailureClassifier {
    typealias Cause = ProfileExecutionFailureCause

    func causes(_ error: any Error) -> [Cause] {
        switch error {
        case let failure as ProfileExecutionFailure: return failure.causes
        case let error as ProfileExecutionError: return [host(error)]
        case let error as XcircuiteWorkspaceStoreError: return [workspace(error)]
        case let error as SPICEExactSourceError: return [source(error)]
        case let error as SPICESimulationPreparationError: return spice(error)
        case let error as SPICESimulationCapacityError:
            switch error {
            case .elements(let boundary, let limit, let requested):
                return [Cause("SPICE_ELEMENT_CAPACITY_EXCEEDED", ["boundary": boundary.rawValue,
                    "limit": String(limit), "requested": String(requested)])]
            case .transformBytes(let limit, let requested):
                return [Cause("SPICE_TRANSFORM_CAPACITY_EXCEEDED", ["limit": String(limit), "requested": String(requested)])]
            }
        case let error as AnalysisError: return [analysis(error)]
        case let error as TransientExecutionError: return [transient(error)]
        case let error as SPICENodeVoltageResolutionError: return nodeVoltage(error)
        case let error as MOSResolutionFailure: return mosResolution(error)
        case let error as DiodeResolutionFailure: return diodeResolution(error)
        case let error as DiodePreparationFailure: return diodePreparation(error)
        case let error as DiodeSchemaFailure: return diodeSchema(error)
        case let error as TemperatureFailure: return [temperature(error)]
        case let error as OperatingConditionsError: return [operatingConditions(error)]
        case let error as MOSPreparationFailure: return [mosPreparation(error)]
        case let error as MOSBindingFailure: return [mosBinding(error)]
        case let error as SPICESimulationResources.ResourceError:
            switch error {
            case .invalidPolicy: return [Cause("SPICE_INVALID_RESOURCE_POLICY")]
            case .workLimit: return [Cause("SPICE_WORK_LIMIT")]
            case .hashLimit: return [Cause("SPICE_HASH_LIMIT")]
            case .storageLimit: return [Cause("SPICE_STORAGE_LIMIT")]
            case .cancelled: return [Cause("SPICE_RESOURCE_CANCELLED")]
            }
        case let error as SPICENativePreparationError:
            switch error {
            case .osdi(let failure): return [Cause("SPICE_OSDI_PREPARATION_FAILED")] + osdi(failure)
            case .osdiCleanup(let failure):
                return [Cause("SPICE_OSDI_PREPARATION_CLEANUP_FAILED")] + causes(failure.primary) + osdi(failure.secondary)
            case .evaluationEnvironment(let cause): return nested("SPICE_NATIVE_EVALUATION_ENVIRONMENT_FAILED", cause)
            case .diodePreparation(let cause): return [Cause("SPICE_NATIVE_DIODE_PREPARATION_FAILED")] + diodePreparation(cause)
            case .invalidLimits: return [Cause("SPICE_NATIVE_INVALID_LIMITS")]
            case .mosPreparation(let cause): return nested("SPICE_NATIVE_MOS_PREPARATION_FAILED", cause)
            case .mosBinding(let cause): return nested("SPICE_NATIVE_MOS_BINDING_FAILED", cause)
            case .capacityExceeded: return [Cause("SPICE_NATIVE_CAPACITY_EXCEEDED")]
            case .unsupportedCapability(let capability): return [Cause("SPICE_NATIVE_UNSUPPORTED_CAPABILITY", ["capability": capability])]
            case .compile(let cause): return nested("SPICE_NATIVE_COMPILE_FAILED", cause)
            case .binding(let cause): return nested("SPICE_NATIVE_BINDING_FAILED", cause)
            case .resource(let cause): return nested("SPICE_NATIVE_RESOURCE_FAILED", cause)
            }
        case let error as SPICENativeExecutionError:
            switch error {
            case .osdi(let failure): return [Cause("SPICE_OSDI_EXECUTION_FAILED")] + osdi(failure)
            case .osdiCleanup(let failure):
                return [Cause("SPICE_OSDI_EXECUTION_CLEANUP_FAILED")] + causes(failure.primary) + osdi(failure.secondary)
            case .cancelled: return [Cause("SPICE_NATIVE_CANCELLED")]
            case .invalidOutput: return [Cause("SPICE_NATIVE_INVALID_OUTPUT")]
            case .unsupportedCapability(let capability): return [Cause("SPICE_NATIVE_UNSUPPORTED_CAPABILITY", ["capability": capability])]
            case .mosPreparation(let cause): return nested("SPICE_NATIVE_MOS_PREPARATION_FAILED", cause)
            case .numerical(let cause): return nested("SPICE_NATIVE_NUMERICAL_FAILED", cause)
            case .binding(let cause): return nested("SPICE_NATIVE_BINDING_FAILED", cause)
            case .resource(let cause): return nested("SPICE_NATIVE_RESOURCE_FAILED", cause)
            }
        case let error as STAPreparationError:
            switch error {
            case .input(let cause): return nested("STA_INPUT_FAILED", cause)
            case .liberty(let cause): return nested("STA_LIBERTY_FAILED", cause)
            case .configurationMismatch: return [Cause("STA_CONFIGURATION_MISMATCH")]
            case .unsupportedRandomSeed: return [Cause("STA_UNSUPPORTED_RANDOM_SEED")]
            case .unsupportedBoundedTransformAccounting: return [Cause("STA_UNSUPPORTED_TRANSFORM_ACCOUNTING")]
            case .characterization(let reason): return [Cause("STA_CHARACTERIZATION_FAILED", ["reason": reason])]
            case .capacity(let reason): return [Cause("STA_CAPACITY_EXCEEDED", ["reason": reason])]
            case .cancelled: return [Cause("STA_CANCELLED")]
            case .underlying(let cause): return nested("STA_PREPARATION_FAILED", cause)
            }
        case let error as STAExecutionError:
            switch error {
            case .cancelled: return [Cause("STA_CANCELLED")]
            case .underlying(let cause): return nested("STA_EXECUTION_FAILED", cause)
            }
        case let error as TimingError: return [timing(error)]
        case let error as LibertySourceError: return liberty(error)
        case let error as PDKAdmissionResourceError: return [resource(error)]
        case let error as PDKProfileValueError: return value(error)
        case let error as PDKProfileConsumptionError: return consumption(error)
        case let error as PDKProfileAdmissionError: return admission(error)
        case let error as DecodingError:
            let code: String
            let context: DecodingError.Context
            switch error {
            case .typeMismatch(_, let value): code = "PROFILE_JSON_TYPE_MISMATCH"; context = value
            case .valueNotFound(_, let value): code = "PROFILE_JSON_VALUE_MISSING"; context = value
            case .keyNotFound(let key, let value):
                return [Cause("PROFILE_JSON_KEY_MISSING", ["key": key.stringValue, "path": codingPath(value)])]
            case .dataCorrupted(let value): code = "PROFILE_JSON_CORRUPTED"; context = value
            @unknown default: return [Cause("PROFILE_JSON_UNRECOGNIZED_ERROR")]
            }
            return [Cause(code, ["path": codingPath(context), "reason": context.debugDescription])]
        case let error as CocoaError: return [Cause("PROFILE_COCOA_ERROR", ["domain": CocoaError.errorDomain, "code": String(error.code.rawValue)])]
        case let error as POSIXError: return [Cause("PROFILE_POSIX_ERROR", ["code": String(error.code.rawValue)])]
        case is CancellationError: return [Cause("PROFILE_CANCELLED")]
        default: return [Cause("PROFILE_UNCLASSIFIED_CAUSE", ["description": String(describing: error)])]
        }
    }

    private func osdi(_ error: OSDIAdapterFailure) -> [Cause] {
        switch error {
        case .runtime: [Cause("OSDI_RUNTIME_FAILED")]
        case .integration: [Cause("OSDI_INTEGRATION_FAILED")]
        case .invalidTopology: [Cause("OSDI_INVALID_TOPOLOGY")]
        case .invalidMatrixMapping: [Cause("OSDI_INVALID_MATRIX_MAPPING")]
        case .identityMismatch: [Cause("OSDI_IDENTITY_MISMATCH")]
        case .conditionsMismatch: [Cause("OSDI_CONDITIONS_MISMATCH")]
        case .unsupportedNature(let node, let unknown, let residual):
            [Cause("OSDI_UNSUPPORTED_NATURE", ["node": String(node), "unknown": unknown, "residual": residual])]
        case .collapsedExternalNets: [Cause("OSDI_COLLAPSED_EXTERNAL_NETS")]
        case .unsupportedAnalysis: [Cause("OSDI_UNSUPPORTED_ANALYSIS")]
        case .capacityExceeded: [Cause("OSDI_CAPACITY_EXCEEDED")]
        case .cancelled: [Cause("OSDI_CANCELLED")]
        case .busy: [Cause("OSDI_BUSY")]
        case .closed: [Cause("OSDI_CLOSED")]
        case .nonfiniteEvaluation: [Cause("OSDI_NONFINITE_EVALUATION")]
        case .invalidNoiseSources: [Cause("OSDI_INVALID_NOISE_SOURCES")]
        case .invalidIntegration: [Cause("OSDI_INVALID_INTEGRATION")]
        case .transientSessionRequired: [Cause("OSDI_TRANSIENT_SESSION_REQUIRED")]
        case .transientTimeStepExceedsBound(let requested, let maximum):
            [Cause("OSDI_TIMESTEP_EXCEEDS_BOUND", ["requested": String(requested), "maximum": String(maximum)])]
        case .cleanupPending(let cause, _): [Cause("OSDI_CLEANUP_PENDING")] + osdi(cause)
        case .cleanup(let primary, let secondary): [Cause("OSDI_CLEANUP_FAILED")] + osdi(primary) + osdi(secondary)
        }
    }

    func nested(_ code: String, _ cause: any Error) -> [Cause] { [Cause(code)] + causes(cause) }
    private func codingPath(_ context: DecodingError.Context) -> String { context.codingPath.map(\.stringValue).joined(separator: ".") }

    private func host(_ error: ProfileExecutionError) -> Cause {
        switch error {
        case .invalidRequest(let reason): Cause("PROFILE_INVALID_REQUEST", ["reason": reason])
        case .authorityUnavailable: Cause("PROFILE_AUTHORITY_UNAVAILABLE")
        case .exactDatabaseMismatch(let reason): Cause("PROFILE_EXACT_DATABASE_MISMATCH", ["reason": reason])
        case .profileMismatch: Cause("PROFILE_IDENTITY_MISMATCH")
        case .preparationMismatch(let reason): Cause("PROFILE_PREPARATION_MISMATCH", ["reason": reason])
        case .unsupportedScope(let scope): Cause("PROFILE_UNSUPPORTED_SCOPE", ["scope": scope])
        case .outputMismatch(let reason): Cause("PROFILE_OUTPUT_MISMATCH", ["reason": reason])
        case .resumeMismatch(let reason): Cause("PROFILE_RESUME_MISMATCH", ["reason": reason])
        case .cleanupFailed(let reason): Cause("PROFILE_CLEANUP_FAILED", ["reason": reason])
        }
    }

    private func source(_ error: SPICEExactSourceError) -> Cause {
        switch error {
        case .invalidPolicy: Cause("SPICE_INVALID_SOURCE_POLICY")
        case .invalidSourceKey: Cause("SPICE_INVALID_SOURCE_KEY")
        case .duplicateSource(let key): Cause("SPICE_DUPLICATE_SOURCE", ["sourceKey": key])
        case .undeclaredSource(let key): Cause("SPICE_UNDECLARED_SOURCE", ["sourceKey": key])
        case .sourceDrift(let key): Cause("SPICE_SOURCE_DRIFT", ["sourceKey": key])
        case .unsupportedDigest(let algorithm): Cause("SPICE_UNSUPPORTED_DIGEST", ["algorithm": algorithm])
        case .invalidUTF8(let key): Cause("SPICE_SOURCE_INVALID_UTF8", ["sourceKey": key])
        case .undeclaredDependency(let parent, let path): Cause("SPICE_UNDECLARED_DEPENDENCY", ["parent": parent, "path": path])
        case .graphMismatch: Cause("SPICE_SOURCE_GRAPH_MISMATCH")
        case .unusedSource(let key): Cause("SPICE_UNUSED_SOURCE", ["sourceKey": key])
        case .workLimit(let kind): Cause("SPICE_SOURCE_WORK_LIMIT", ["kind": kind.rawValue])
        }
    }

    private func spice(_ error: SPICESimulationPreparationError) -> [Cause] {
        switch error {
        case .diodeResolution(let cause, let resourceCause, _):
            [Cause("SPICE_DIODE_RESOLUTION_FAILED")] + diodeResolution(cause)
                + (resourceCause.map { nested("SPICE_RESOLUTION_RESOURCE_FAILED", $0) } ?? [])
        case .condition(let cause, let resourceCause):
            [Cause("SPICE_CONDITION_EVALUATION_FAILED")] + mosResolution(cause.cause)
                + (resourceCause.map { nested("SPICE_RESOLUTION_RESOURCE_FAILED", $0) } ?? [])
        case .resolution(let cause, let resourceCause):
            [Cause("SPICE_RESOLUTION_FAILED")] + mosResolution(cause)
                + (resourceCause.map { nested("SPICE_RESOLUTION_RESOURCE_FAILED", $0) } ?? [])
        case .invalidPolicy: [Cause("SPICE_INVALID_PREPARATION_POLICY")]
        case .missingAnalysis: [Cause("SPICE_ANALYSIS_MISSING")]
        case .unsupportedCapability(let capability): [Cause("SPICE_UNSUPPORTED_CAPABILITY", ["capability": capability])]
        case .invalidSupplyBinding(let reason): [Cause("SPICE_INVALID_SUPPLY_BINDING", ["reason": reason])]
        case .missingConditionCoverage: [Cause("SPICE_CONDITION_COVERAGE_MISSING")]
        case .conditionMismatch: [Cause("SPICE_CONDITION_MISMATCH")]
        case .resource(let cause): nested("SPICE_RESOURCE_FAILED", cause)
        case .source(let cause): nested("SPICE_SOURCE_FAILED", cause)
        case .parser(let cause): nested("SPICE_PARSER_FAILED", cause)
        case .lowering(let cause): nested("SPICE_LOWERING_FAILED", cause)
        case .options(let cause): nested("SPICE_OPTIONS_FAILED", cause)
        case .nodeVoltage(let cause): nested("SPICE_NODE_VOLTAGE_FAILED", cause)
        }
    }

    private func resource(_ error: PDKAdmissionResourceError) -> Cause {
        switch error {
        case .unsupportedAccountingVersion(let version): Cause("PDK_UNSUPPORTED_ACCOUNTING_VERSION", ["version": String(version)])
        case .invalidCost: Cause("PDK_INVALID_RESOURCE_COST")
        case .arithmeticOverflow(let dimension): Cause("PDK_RESOURCE_OVERFLOW", ["dimension": dimension.rawValue])
        case .exhausted(let dimension, let limit, let attempted): Cause("PDK_RESOURCE_EXHAUSTED", ["dimension": dimension.rawValue, "limit": String(limit), "attempted": String(attempted)])
        case .deadlineExceeded: Cause("PDK_DEADLINE_EXCEEDED")
        case .cancelled: Cause("PDK_CANCELLED")
        case .closed: Cause("PDK_RESOURCES_CLOSED")
        case .unsupportedBudgetCapability(let capability): Cause("PDK_UNSUPPORTED_BUDGET_CAPABILITY", ["capability": capability])
        }
    }

    private func value(_ error: PDKProfileValueError) -> [Cause] {
        switch error {
        case .resource(let cause): nested("PDK_VALUE_RESOURCE_FAILED", cause)
        case .invalidID(let id): [Cause("PDK_INVALID_ID", ["id": id])]
        case .duplicateKey(let key): [Cause("PDK_DUPLICATE_KEY", ["key": key])]
        case .unsupportedSchema(let schema): [Cause("PDK_UNSUPPORTED_SCHEMA", ["schema": String(schema)])]
        case .invalidPVT(let reason): [Cause("PDK_INVALID_PVT", ["reason": reason])]
        case .invalidRoute(let route): [Cause("PDK_INVALID_ROUTE", ["route": route])]
        case .missingSelection(let selection): [Cause("PDK_SELECTION_MISSING", ["selection": selection])]
        case .ambiguousSelection(let selection): [Cause("PDK_SELECTION_AMBIGUOUS", ["selection": selection])]
        case .conflictingReference(let reference): [Cause("PDK_REFERENCE_CONFLICT", ["reference": reference])]
        case .noncanonicalEncoding(let reason): [Cause("PDK_NONCANONICAL_ENCODING", ["reason": reason])]
        case .invalidBudget(let reason): [Cause("PDK_INVALID_BUDGET", ["reason": reason])]
        }
    }

    private func consumption(_ error: PDKProfileConsumptionError) -> [Cause] {
        switch error {
        case .resource(let cause): nested("PDK_CONSUMPTION_RESOURCE_FAILED", cause)
        case .value(let cause): nested("PDK_CONSUMPTION_VALUE_FAILED", cause)
        case .invalidStageSubset: [Cause("PDK_INVALID_STAGE_SUBSET")]
        case .stageMismatch: [Cause("PDK_STAGE_MISMATCH")]
        case .profileMismatch: [Cause("PDK_PROFILE_MISMATCH")]
        case .projectionMismatch: [Cause("PDK_PROJECTION_MISMATCH")]
        case .sourceMismatch(let index): [Cause("PDK_SOURCE_MISMATCH", ["index": String(index)])]
        case .cornerMismatch: [Cause("PDK_CORNER_MISMATCH")]
        case .selectionMismatch: [Cause("PDK_SELECTION_MISMATCH")]
        case .unknownMapping(let index): [Cause("PDK_MAPPING_UNKNOWN", ["index": String(index)])]
        case .duplicateMapping(let index): [Cause("PDK_MAPPING_DUPLICATE", ["index": String(index)])]
        case .missingMapping(let index): [Cause("PDK_MAPPING_MISSING", ["index": String(index)])]
        case .executionInputMismatch: [Cause("PDK_EXECUTION_INPUT_MISMATCH")]
        case .executionConfigurationMismatch: [Cause("PDK_EXECUTION_CONFIGURATION_MISMATCH")]
        case .executionBindingMismatch(let index): [Cause("PDK_EXECUTION_BINDING_MISMATCH", ["index": String(index)])]
        case .executionEntryMismatch(let index): [Cause("PDK_EXECUTION_ENTRY_MISMATCH", ["index": String(index)])]
        case .executionContextMismatch(let index): [Cause("PDK_EXECUTION_CONTEXT_MISMATCH", ["index": String(index)])]
        case .unknownExecutionOccurrence(let id): [Cause("PDK_EXECUTION_OCCURRENCE_UNKNOWN", ["occurrenceID": String(id)])]
        case .unrepresentedExecutionContributor(let index): [Cause("PDK_EXECUTION_CONTRIBUTOR_UNREPRESENTED", ["index": String(index)])]
        case .invalidProjection: [Cause("PDK_PROJECTION_INVALID")]
        case .invalidEvidenceReference: [Cause("PDK_EVIDENCE_REFERENCE_INVALID")]
        }
    }

    private func timing(_ error: TimingError) -> Cause {
        switch error {
        case .invalidInput(let reason): Cause("TIMING_INVALID_INPUT", ["reason": reason])
        case .unsupportedSemantic(let format, let semantic): Cause("TIMING_UNSUPPORTED_SEMANTIC", ["format": format, "semantic": semantic])
        case .parseFailure(let format, let line, let reason): Cause("TIMING_PARSE_FAILED", ["format": format, "line": String(line), "reason": reason])
        case .spefOwnership(let cause): Cause("TIMING_SPEF_OWNERSHIP_FAILED", ["reason": cause.localizedDescription])
        case .parasiticReduction(let cause): Cause("TIMING_PARASITIC_REDUCTION_FAILED", ["reason": cause.localizedDescription])
        case .artifactReadFailed(let path, let reason): Cause("TIMING_ARTIFACT_READ_FAILED", ["path": path, "reason": reason])
        case .artifactWriteFailed(let path, let reason): Cause("TIMING_ARTIFACT_WRITE_FAILED", ["path": path, "reason": reason])
        case .artifactDigestMismatch(let path): Cause("TIMING_ARTIFACT_DIGEST_MISMATCH", ["path": path])
        case .artifactSizeMismatch(let path, let expected, let actual): Cause("TIMING_ARTIFACT_SIZE_MISMATCH", ["path": path, "expected": String(expected), "actual": String(actual)])
        case .missingArtifact(let role): Cause("TIMING_ARTIFACT_MISSING", ["role": role])
        case .invariantViolation(let reason): Cause("TIMING_INVARIANT_VIOLATION", ["reason": reason])
        }
    }

    private func liberty(_ error: LibertySourceError) -> [Cause] {
        switch error {
        case .resource(let cause): nested("LIBERTY_RESOURCE_FAILED", cause)
        case .invalidLimit: [Cause("LIBERTY_INVALID_LIMIT")]
        case .invalidCapacity: [Cause("LIBERTY_INVALID_CAPACITY")]
        case .arithmeticOverflow: [Cause("LIBERTY_ARITHMETIC_OVERFLOW")]
        case .invalidUTF8(let offset): [Cause("LIBERTY_INVALID_UTF8", ["byteOffset": String(offset)])]
        case .unsupportedSemantics(let semantic): [Cause("LIBERTY_UNSUPPORTED_SEMANTIC", ["semantic": semantic])]
        case .nestingLimit(let maximum): [Cause("LIBERTY_NESTING_LIMIT", ["maximum": String(maximum)])]
        case .syntax(let line): [Cause("LIBERTY_SYNTAX", ["line": String(line)])]
        case .conversion(let cause): nested("LIBERTY_CONVERSION_FAILED", cause)
        }
    }
}
