# Timing STA

## Purpose and Scope

Own explicit timing-library/corner input selection and native STA flow composition.
Parent: [Xcircuite module](../DESIGN.md). No children.

## Responsibilities and Boundaries

Own `TimingSTAFlowInputs`, `TimingSTALibraryInput`, mapping validation and the STA
stage executor. The host artifact resolver owns verified materialization.
TimingEngine owns process-manifest/source semantics and timing computation.
No timing model, corner identity or source mapping is inferred from paths.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Module](../DESIGN.md) | parent / used by | Runtime specs and exact artifact resolution | Host composition | Both spec validation and direct invocation share mapping admission |
| [TimingEngine ProcessCorners](../../../../../Products/TimingEngine/Sources/STAEngine/ProcessCorners/DESIGN.md) | depends on | Exact requested corners and manifest-bound Liberty | Domain authority | Host validation does not replace manifest/source admission |
| [DesignFlowKernel](../../../../DesignFlowKernel/DESIGN.md) | depends on | FlowExecutionContext, retained artifacts and gates | Run lifecycle | Blocked input cannot become a passed gate |

## Architecture

```text
Runtime spec / typed caller -> explicit libraries [{input, cornerIDs}]
    + selected cornerIDs -> shared coverage/ambiguity admission
    -> verified artifact identities -> STARequest with per-library cornerIDs
    -> native analysis -> exact retained request / result / flow gate
```

## Contracts and Invariants

- Each library has one explicit input reference and nonempty, unique supported
  corner IDs. Selected corner IDs are explicit, nonempty and unique.
- Selected corners have exactly one supplied library. Multiple libraries
  claiming the same corner are ambiguous and rejected. Unselected supported
  corners may remain declared; domain admission validates them independently.
- The same owner validates mappings before direct execution and runtime-spec
  composition. Direct invalid mappings return `TIMING_STA_INPUT_INVALID`, a
  blocked stage/gate, no request/result artifacts and no engine dispatch.
- Each `TimingLibraryReference` retains its resolved exact source identity and
  that library's own declared corner IDs. Global selection remains separately
  in `STARequest.requestedCornerIDs`.
- Legacy raw library-reference lists do not decode as explicit mapped inputs.
  Missing mappings and corner selection are never synthesized.
- Native design IR and verified input identity remain unchanged through binding.
  Retained native results preserve process/corner selection and exact library
  identities, and human review/resume uses those same verified artifacts.
- `maximumInputBytes` is an optional, positive per-input native transform ceiling.
  Absence preserves the existing Native STA default of 1 MiB. A present null,
  malformed value or zero is rejected; a supplied ceiling is never raised from
  an observed input. The immutable runtime specification and plan bind the
  selected ceiling before execution, so resume cannot change it.
- An explicit ceiling uses TimingEngine's public `STAExecutionResources` and
  native `prepare` / prepared `execute` contracts. Each exact input binding is
  admitted against that ceiling before dispatch. An injected engine without
  this resource contract is explicitly refused. Other native limits, Liberty
  accounting and cancellation semantics remain domain-owned and unchanged.

## Runtime Flows

Validate mapping -> resolve exact inputs -> retain request -> native STA -> retain
result -> gate -> review/approval/resume. Domain manifest mismatches return domain
blocked results; host mapping failures stop before artifact resolution/publication.

## State, Ownership, and Lifecycle

Inputs and executor are Sendable values. No shared mutable state, raw pointers or
target-dependent isolation are added. Workspace infrastructure owns persistence.

## Failure, Concurrency, and Constraints

Mapping failures use `TimingSTAInputError` and structured blocked flow diagnostics.
Resolution/persistence failures retain existing explicit failure handling.
Cancellation is propagated through the existing flow cancellation contract.
Validation is bounded by supplied libraries and declared corner IDs.
An input exceeding an explicit byte ceiling or a native preparation refusal
produces a blocked stage with its cause; it cannot publish a successful result.
This ceiling does not claim strict accounting of every native transform.

## Verification and Change Impact

[TimingSTAFlowStageExecutorTests](../../../Tests/XcircuiteTests/TimingSTAFlowStageExecutorTests.swift)
owns schema round-trip and mapping rejection. [TimingHeadlessFlowTests](../../../Tests/XcircuiteTests/TimingHeadlessFlowTests.swift)
owns actual native two-corner results, retained identities and approval/resume.
Those owners also verify absent/valid/invalid byte-ceiling decoding and actual
small-ceiling refusal. The physical candidate fixture supplies a separately
owned bounded ceiling for its measured complete SPEF and verifies native STA.
Runtime-spec input/coverage tests and the retained native runtime fixture verify
composition. A library-input schema change affects those callers, the runtime
validator and exact TimingEngine dependency pin; other engines remain separate.
