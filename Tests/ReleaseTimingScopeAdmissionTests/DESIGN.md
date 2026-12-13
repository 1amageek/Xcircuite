# Release Timing Scope Admission Tests

## Purpose and Scope

Verify the host release intake boundary. Parent: [Xcircuite](../../DESIGN.md).
No child design units.

## Responsibilities and Boundaries

Own a single invocation-local fixture that executes public native STA/SI,
retains exact inputs and raw outputs, and builds artifact-backed process
qualification through the public builder. The qualification fixture proves
trust binding, not independent physical accuracy or a foundry qualification.
The production scope decision belongs to the host assembler.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Host module](../../Sources/Xcircuite/DESIGN.md) | verifies | Native timing release admission | Analytical completion versus production scope | Blocked prerequisites cannot be waived |
| [Reduction](../../../../Products/TimingEngine/Sources/TimingCore/ParasiticReduction/DESIGN.md) | depends on | Source-preserving approximation evidence | Actual native loads and loss inventory | Empty loss is not distributed analysis |
| [Signal integrity](../../../../Products/TimingEngine/Sources/SignalIntegrityEngine/DESIGN.md) | depends on | Current completed-result constructor and decoder | Settings and reduction policy must agree | Missing reduction is malformed completed SI, regardless of producer |
| [ToolQualification](../../../../Foundation/ToolQualification/DESIGN.md) | depends on | Retained corpus/oracle/health builder | Fully bound trust fixture | Policy ID is not algorithm version |
| [ReleaseEngine](../../../../Products/ReleaseEngine/DESIGN.md) | depends on | Signoff evaluator and scoped waiver | Final blocked authority | No release publication |

## Architecture

```text
Unique workspace -> actual native STA/SI -> retained request/result/raw outputs
    -> public process qualification -> release assembler -> signoff + waiver
                                  ordinary Flow -> completed numerical gate
```

## Contracts and Invariants

Completed, violation-free native results with complete modes/corners and exact
qualified inputs/raw outputs remain blocked for production with loss present or
loss absent. STA omission still reaches the assembler's blocked-scope admission.
Current completed SI requires reduction policy identity to match its exact
effective configuration. The omitted-SI controls preserve a legal native complete
result and raw settings, remove only reduction from a retained negative wire,
and require semantic constructor, decoder and assembler rejection. The exact
invariant diagnostic distinguishes semantic refusal from a checksum failure.
Changing producer identity does not permit malformed completed SI. A scoped
waiver cannot convert these failures into release authority. Explicit
non-distributed evidence is blocked for other producer IDs too.
An identity-control case re-envelops actual native numerical results through public
constructors with a fixture external ID. This tests scope dispatch, not external
tool execution or accuracy. Ordinary cap-load Flow completion is preserved.
Failed-envelope controls preserve actual native completed execution, numerical
payload, exact inputs and raw outputs, then use public result constructors to
change only retained status. Actual native failure envelopes have no raw output
inventory and do not meet release raw-evidence prerequisites. These controls
prove status-independent non-waivable scope admission, not native failure
execution or numerical accuracy.
Qualification fixture chronology uses whole-second dates so the public
corpus/oracle/health canonical ISO-8601 codec retains the exact checkedAt and
qualifiedAt comparison. Those three retained result types use their owner's
canonical encoding. The final process record uses ordinary JSONEncoder Codable,
matching the existing host ProcessQualificationEvidenceBuilderFlowStageExecutor
writer and release assembler reader; its top-level Date fields use normal Codable
encoding. The fixture does not substitute the process record's separate canonical
export format for that host wire. The public builder and validator remain active.
All fixture artifacts are retained and read through verified public
readers; no qualification-validator mock bypasses admission.

## State, Ownership, and Lifecycle

Each test owns a unique temporary root, workspace and bindings. No mutable global
fixture, shared filesystem location or cache is used. Cleanup is explicit.

## Verification and Change Impact

Parameterized tests exercise both native producers and the three retained
evidence conditions, using the same fixture owner. Root orchestration owns the
timeout-bound stable-snapshot build/test run. Changes to scope admission require
rechecking ordinary completion, assembler provenance/qualification prerequisites,
and the actual non-waivable signoff result.
