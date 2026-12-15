# Xcircuite acceptance

[Package design](DESIGN.md) defines composition. The [host module](Sources/Xcircuite/DESIGN.md)
owns comparison of already generated waveform artifacts.

## Golden corpus diagnostics

The corpus runner must describe a typed undefined parameter failure with
the text `Undefined parameter` and its symbol ID alongside the original
error details. SimulationGoldenCorpusTests must distinguish this failure
from an undefined subcircuit and reject infrastructure failures even in
negative cases. Expected failure matching remains case-sensitive.

## Waveform comparison grid

Compare voltages and currents at reference sweep coordinates. Row-wise
comparison requires identical grids, including repeated coordinates. A
different grid requires linear alignment. A request disabling alignment
must fail on different grids. Preserve the existing absolute and relative
limits, denominator and full coverage gates. Invalidate prior delta results
from mismatched grids until recomputed from the original waveforms.

| Input | Required evidence |
|---|---|
| Same line on different femtosecond grids | Both services recover the line and detect a changed slope even with identical row values. |
| Missing range | A partial or disjoint sweep fails even within the absolute sweep tolerance. The tolerance can admit one adjacent floating-point value at a corresponding endpoint of overlapping intervals to account for rounding. |
| Exact knots and extreme finite values | Select exact samples directly. Avoid intermediate overflow when computing linear weights or values. |
| Golden corpus | Retain the reference CSVs and all numeric gates. DC and AC require identical grids. The transient RC step uses alignment to compare the adaptive solution at all 67 reference times. |

WaveformCSVGridAlignerTests cover both services. Verify saved CLI reports,
the golden corpus and the distributed RC comparison against independent
linear interpolation. This is a stateless numerical change with no changes
to lifecycle, artifact schema or approval.

## Post-layout duty cycle

For each waveform on its own nondecreasing sweep, measure the fraction of
elapsed time at or above the midpoint of its extrema. Each interval is linear.
Zero-duration intervals contribute no time. A trace spanning no time or an
unrepresentable duration has no duty measurement. Preserve existing transition,
frequency and gate semantics. Re-evaluate historical measurements from the
original CSV before reusing them for planning.

| Path | Acceptance |
|---|---|
| CSV → comparison → saved report | Inserting collinear samples must preserve duty. Verify crossing fractions, plateaus, repeated timestamps, a single point and report reload in PostLayoutDutyCycleTests. |
| Simulation → comparison → gate | Compare ring oscillator results against independent integration on both original grids. Preserve frequency and gate failure for the same pair. |

Only invocation-local scalar arithmetic changes. The host service requires
linear time and constant extra storage for the measurement. No new state
transition, shared mutable state, lifecycle or persisted field is introduced.

## Standalone numeric repair

The [CLI composition](Sources/XcircuiteFlowCLISupport/DESIGN.md) must pass
`run-numeric-repair-loop` through the existing authenticated host selection.
Its help remains available without opening storage. No configuration means
no implicit authority. An invalid configuration must fail before run access.

Exercise the normal command entry point with a managed SQLite database, a
retained planning problem and source, an exact base and a bounded candidate.
Require committed candidate evidence and a typed rejection for an independent
LVS mismatch. Reopen the database and verify that main is unchanged.
The command reuses existing session, shutdown and candidate transitions.

### Exact change selection

The default generator includes a nominal reference. For a database repair,
compare whole assignment vectors to the exact source-bound revision before
applying either count limit. A reference equal to that revision must not
consume a candidate or child slot. Keep changed nominals in rank order.
Only proven identical, valid numeric targets can be removed. Missing,
duplicated, nonnumeric or unrepresentable targets still reach normal typed
validation. Ordinary planning retains its reference.

| Condition | Evidence required |
|---|---|
| One slot, base is nominal | A distinct committed child, verified patched value, independent LVS rejection and unchanged main |
| One slot, different nominal | Nominal edit remains first |
| Only unchanged values | No candidate execution and explicit empty-selection error |
| Unknown target | Failed preparation child and original typed error |
| Unreadable or mismatched base | Selection failure before any child |

The [bounded admission model](docs/formal/RepairSelection.tla) checks
read failure, ordered admission, limits and absence of unchanged children.
The actual numeric comparison, SQLite close, artifact identity and LVS outcome
require runtime tests.

## Agent planning diagnostics and admission

Repair workflows consume [workspace artifact bindings](Sources/Xcircuite/DESIGN.md).
For explicit missing metric reports, planning must throw explicitPathNotFound
with the original project path. Tampered local inputs to parameter generation
and plan synthesis must fail with the same path as the retained binding, plus
the integrity status. Service availability remains qualified.

PEX translation must retain the exact summary identity, input references,
violations and repair objectives. Only a registered mutation can make an
objective executable. Without one, validation must diagnose the unregistered
actions and CLI generation must refuse publication. Selected operations that
need exact execution or verification inputs must keep requiring those inputs.
Existing lifecycle, authorization and dispatch transitions are unchanged.

## Candidate evidence acceptance

The lineage, commit binding and Sky130 agent loop suites must exercise the
current workspace and actual-cell contracts without bypassing admission.

| Boundary | Expected result |
|---|---|
| Dependency audit | Retain both the content and a distinct interface receipt of kind `.evidence`. Omitting either must fail the audit. |
| Import resolution | Publish the immutable layout as a stage output and its result through the run-control writer. Resolve after finalization and bind the imported content to the exact candidate commit. |
| Synthesis consumption | Match the request binding followed by the ordered, deduplicated request inputs. The unconstrained sample uses RTL and Liberty. A separate project PDK binding remains mandatory for dependency resolution and release evidence. |
| Acceptance | Both reference lineages must pass the existing stage, evidence and revision checks. These fixtures demonstrate behavior only and do not qualify a manufacturing process. |

These checks exercise existing transitions. They do not change runtime
ownership, execution limits or authorization.

For the candidate DRC attestation, the caller must pin the fixture policy in
the requirement before checking the stage result. Keep rejecting an unrelated
commit receipt in place of the actual layout. For selected CLI actions, use a
registry with both verification stages required by the layout facet. A
semantic selection alone cannot supply exact verification inputs. Regeneration
must consume the retained rejection and name the registered layout operation
in the persisted draft. Draft generation makes no claim of an executed edit.

Apply the same caller-pinned assessment to standard mask handoff to LVS.
The runtime must verify every declared layout format and retain the actual
comparison result. For DRC, LVS and PEX draft translation against an empty
registry, validate each hint and require exactly one maturity mismatch and
one missing mutation error per action. Keep the positive registered DRC
proposal and the CLI refusal for missing registry coverage.

The runtime spec rejects simultaneous LVS layout netlist and mask inputs, and
simultaneous PEX source path and reference inputs. Report the exact stage and
fields before any execution. The CLI must block DRC without required corpus
evidence, select no tool and retain the rejection in the toolchain manifest.

## Rejected feedback selection

Candidate generation and symbolic planner families must resolve a requested
rejection history from the same run by logical ID or exact content ID.
A supplied path narrows the selection. Explicit identifiers with no match,
ambiguous matches, non-text bindings, content changes and foreign runs must
fail before publishing a draft. Only absence of the implicit default permits
empty feedback. Preserve explicit project-relative file input without an ID.
Verify CLI dispatch by content ID and by logical ID, invalid selections and
tampered bytes. Require the resulting trace to retain the selected path and
feedback counts. This changes selection and reading, without modifying
publication transitions, authorization or ledger state.

Verify refreshed audits against the new manifest binding. Reading the
superseded digest must fail. Calibration traces must contain the complete
references of the threshold profile, cost calibration and Pareto candidates.
Check ambiguous, missing, mismatched and tampered feedback before publishing.

## Manifest coverage diagnostics

For available PEX records, select by project path and logical ID. Diagnose
byte count and SHA-256 independently, in that order, for each indexed
binding in all three engines. Require the full reference and
producer for acceptance even when both content checks pass. Missing IDs,
descriptor changes and producer changes must fail as unindexed. Preserve
the shared duplicate path check and allow distinct aliases of one binding.
DRC and LVS retain their path-based lookup and independent producer checks.
Verify these cases in the PEX and signoff executor suites. This is a local
comparison of immutable records with no change to publication or storage.

## Terminal rejection history

A completed run keeps its original rejection file immutable. A successful
post-run rejection appends exactly one distinct rejection ID to the last
retained history, including any entries from before completion. Publish
the new JSONL snapshot and the action referencing its predecessor together.
Reject broken chains, duplicate IDs, wrong-run records and tampered bytes.
Concurrent writers may retry a stale read within the existing eight-attempt
budget. A stale writer must never publish a divergent history. Preserve
explicit snapshot selection and refuse ambiguous feedback selectors.

| Check | Evidence required |
|---|---|
| Read → publish → reload | Preserve the original bytes and every prefix, with exact action inputs and outputs. |
| Two writers | Serialize distinct records without losing either, reject replay of a duplicate and refuse stale publication. |
| Invalid history | Fail before a new snapshot or ledger revision becomes visible. |

The bounded [history model](docs/formal/RejectionHistory.tla) checks the
ordering rule. File attestation and transaction behavior require host tests.

## Simulation resource diagnostics

An ordinary simulation stage must expose native preparation capacity refusal
as `SPICE_NATIVE_CAPACITY_EXCEEDED` and a transient limit reached directly or
inside native numerical execution as `SPICE_EXECUTION_LIMIT_EXCEEDED`.
Keep the original diagnostic message, failed gate and stage. Verify that the
attempt record shows one failure under a retry policy selecting only
`SIMULATION_EXECUTION_ERROR`. An explicitly selected resource code remains
subject to the existing retry policy. Unclassified transient failures retain
the generic code. Recheck real distributed RC runs and a comparison failure
after two successful simulations.

## Candidate preflight diagnostics

An integrity gate requires the project root of its workspace. Block absent
or different roots before reading. On the matching root, preserve the
workspace verifier's typed integrity findings including expected and actual
digests or byte counts. Verify each failure and successful reads in the
candidate verifier suite. Rejection classifications identify exact artifact
content IDs as defined by CircuiteFoundation. Logical labels alone do not
distinguish snapshots. Check symbolic bindings using both an unregistered
operation and a registered mutation at its projected maturity. This changes
only preflight checks and diagnostic reporting, without new state or I/O.

## Native stream-out attribution

| Stage output | Producer recorded by the flow |
| --- | --- |
| Exact native stream binding identified by the returned manifest | Requested generator ID and version with the native execution build |
| Native packaging result and handoff | Packaging engine |
| Injected packaging result | Reported engine, without inferring a native generator |

A blocked geometric XOR gate must retain the same attribution as successful
stream persistence. Match the full binding even when the source and stream
share a digest. Reject an inconsistent native manifest before publishing the
stage result. This projection introduces no new storage or state transitions.
ReleaseFlowStageExecutorTests checks identical bytes, distinct producers,
blocked handoff and preservation of authorization errors in the gate and file.

## Missing local review artifacts

| Root-relative access result | Workspace verification | Review integrity |
|---|---|---|
| resourceUnavailable from the local descriptor reader | missingArtifact with the exact relative path | missingFile with the same path |
| Rejected link or inaccessible path | readFailed | unreadableFile |
| Changed byte count or digest | artifactIntegrityFailed | Preserve the observed discrepancy |

Use the classification from the original checked read. No additional path
lookup, state transition or storage is needed. XcircuiteWorkspaceStoreTests
covers the throwing and nonthrowing paths. Studio must distinguish a deleted
report from changed reports in one retained run.

## Native compact-model migration

CoreSpice owns model selection, explicit OSDI binding and numerical preparation.
The built-in host and profile requests cannot authenticate a compact model by
a level, a version, or a stress iteration count. Preserve the original source
of a refused level 49 or 54 card. A removed preparation option must fail
before evaluating its expression. A rejected deck yields no successful
simulation record. Retain classical devices, native noise and source conditions.
This migration adds no storage or lifecycle. Positive BSIM execution requires
a separate exact model binding and new numerical evidence.

## Retained review and CLI lifecycle

The review commands retain the original run artifacts. A new action publishes
its immutable content reference with its logical role and location in the
updated ledger, manifest and evidence. Evidence retains the original provenance.
Compare validation locations to the root-qualified availability description.
Dashboard, contract and history inputs must be retained before the run
completes. A later request can reuse identical retained inputs. Registering a
new immutable input in the terminal ledger must fail. Raw workspace writes
do not register an input or establish evidence.

## Analytical waveform reference v2

Retain the v1 suite, waveform CSVs and historical results unchanged.
The v2 acceptance suite uses the same decks, ordered sample coordinates,
variable coverage, diagnostic expectations, interpolation rules, denominator
and both 1e-9 limits. The suite ID distinguishes the references. Keep the
wire schema at version 1. A failed case still fails the suite.

| Input | Independent reference |
|---|---|
| DC, 1 kOhm | V = sweep, source current = -V/R |
| AC, 1 kOhm and 159.1549 nF | H = 1/(1 + j 2 pi f RC), input = 1 + 0j, output = H, source current = (H - 1)/R |
| Transient, 1 kOhm and 1 uF | The pulse rises linearly for 1 ps. With a = rise/RC and u = t/RC, Vout = (u - 1 + exp(-u))/a during the rise. Afterwards Vout = 1 - exp(a-u) (1 - exp(-a))/a. Source current = (Vout - Vin)/R. |

Run python3 scripts/analytical-waveforms.py to check reproduction and
xcircuite-flow assess-simulation-golden-corpus with the analytical-v2
suite to measure the solver. Require the report and each expected gate
to agree. The generator reads only the header and axis from v1 waveforms.
Check all 67 transient samples. Compare native time points separately to
diagnose interpolation error.

## Retained platform test timestamps

Capture each start and completion once as a CircuiteFoundation execution
timestamp. Persist the corresponding Foundation dates in the execution
record and the same timestamps in provenance. Require exact equality after
JSON reload. Preserve schema 2, tool and command binding, digest checks,
exit status and refusal of altered evidence. A simulated process can test
the receipt contract only.

## Platform readiness operation identity

The schema 5 assessor must require the exact electrical-signoff operation ID
exported by the electrical domain in standalone, Agent and post-layout coverage.
The standalone verification gate uses that same key. Removal of the operation
must expose missing coverage, including its gate, even if the domain remains.
With an empty registry declared operations remain planned. The API and CLI
must request implementation and test evidence, and must not infer readiness,
execution authority or qualification from declarations.

## Pole-zero flow evidence

The flow persists the CoreSpice waveform projection and its actual roots.
Verify the ordered complex columns, one index-zero row, SI units, DC gain
and measurements against both H(s) = 1/(1+sRC) and H(s) = (1+sRC)/(2+sRC)
with RC = 1 microsecond. No placeholder zero is valid for the low-pass case.

## Optional transient controls for waveform assessment

The golden corpus caller may supply one immutable transient sampling policy.
The CLI accepts a single `--transient-policy <path>` JSON object containing
`gradedGridResolution` (UInt32 at least two) and `limits` (all seven positive
CoreSpice TransientExecutionLimits). Decode and validate before running a case.
Keep the original policy when this option is absent. Never infer settings from
the suite ID, reference values, tolerance, case name or requested gate outcome.

| Boundary | Guarantee |
|---|---|
| API and CLI | Use the same resolved controls for every transient preparation and solve. Reject a second caller option and conflicting source grid or limit options. A conflict cannot satisfy an expected failure. |
| Retention | Include the explicit settings in the report for exact replay. Legacy reports retain their existing shape and absent controls. Do not change the suite or existing flow policy. |
| Verification | Retain v1 and its observed failures. Require both public entry points to pass all five analytical-v2 cases with identical inputs, 67 transient coordinates and both 1e-9 limits under explicit controls. Check a real budget exhaustion, conflict, invalid controls, unchanged defaults and repeated output. |

## Separate terminal SPEF for timing

An optional staSPEFCornerID on the PEX stage selects one successful corner.
Omission preserves the legacy encoded spec, extraction and same-byte alias.
Require one available producer round trip and one IR at that corner. Recreate
the producer serialization from that IR, verify byte equality and publish a
separate immutable primary STA view through the PEX canonical terminal writer.
A missing, ambiguous, inconsistent or unrepresentable source must fail the
request without a successful timing handoff. No inferred token substitutions.
The original and physical candidate inverter suites must verify retained
binding identity, exact terminal coverage and element multiplicity, endpoints
and values across both PEX parses, then check actual STA consumption.

## Native stage fixture evidence

The scan Liberty output must explicitly reference the declared sequential
state. A completed ERC violation has an actual finding matching the count and
the retained repair candidate. The original wide mirrored access rectangle
admits three terminal endpoints and must block without a physical snapshot.
A narrower port admits one terminal at (6500, 3300). With horizontal
tracks through the port require a direct metH endpoint with no local via.
With the last horizontal track at 3100 require metV and a contained hv
contact. Require native routing, actual DEF and LEF, exact endpoint
and via contact identity, 0.141 ohm, unchanged IR and current-density checks.
No endpoint selection is performed by the host when access is ambiguous.

## Runtime trust fixture and retry checks

Corpus-checked DRC and LVS test requests must pin the test authority's
expected assessment policy by tool ID before evaluation, independently of
the descriptor and returned evidence. Missing or cross-tool policy must block
execution before any attempt. This synthetic qualification exercises runtime
trust logic only. A retry test must require the exact attempt count before
indexing live or retained attempts. A persisted registry projection includes
PDK and tool qualification domains and preserves declared-only operations.

Promotion assessment fingerprints must name the exact local root and path
in API and CLI responses. The manifest stores the relative path.

For a 32-stage native DRC run require a nonempty, contiguous live prefix
within the 20-second subscription and verify completion of all stages.
After execution, follow from the last delivered sequence with no waiting.
The terminal snapshot must be successful and the combined stream must have
exactly 66 ordered events, including when the first subscription completed.

## Retained multi-engine review handoff

The geometry smoke flow uses an explicitly synthetic two-net extraction
matching the STA inverter, distinct from the opaque floorplan input.
Require a digest-bound process/corner Liberty mapping and a verified tt
timing projection separate from the source SPEF. Verify the LVS request
against the original GDS identity with input role and producer, and all
execution inputs against that request. Require human review gating and
same-run resume without re-executing successful stages. This is a test
decision and no external approval or manufacturing qualification.

## Signal integrity admission and retained flow results

Use TimingEngine schema 4. Test the existing unrelated victim and aggressor
names as a blocked design join. With the same physical values on the actual
out and in nets require a completed calculation, one failed numerical gate,
1.38 ps delta delay against 1 ps and exact reduction identity in the retained
report. Require completed SI with missing reduction to be rejected through
construction, persisted decoding and release intake, for either producer.
