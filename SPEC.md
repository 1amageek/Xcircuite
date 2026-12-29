# Xcircuite acceptance

[Package design](DESIGN.md) defines composition. The [host module](Sources/Xcircuite/DESIGN.md)
owns comparison of already generated waveform artifacts.

## Responsibility boundary

An agent or a person authors every design change. Xcircuite admits, executes and
records it. The governing rule is the workspace
[responsibility separation](../../AGENTS.md).

| Concern | Caller supplies | Xcircuite returns |
|---|---|---|
| Design change | Operation, target, values, exact base revision, budget and author | Admission result, candidate revision, exact diff |
| Parameter sweep | Every point, its order and the verification for each point | One recorded outcome per point |
| Verification | Requirements and their criteria | Dispatch results, verdicts and evidence |
| Approval | Verdict, reviewer and reviewer kind | Recorded decision and promotion eligibility |

Xcircuite must not derive an objective, operation, edit amount, weight, ranking,
topology, device size, layout constraint or retry from a diagnostic. No public API,
command, artifact, catalog entry or diagnostic may carry such a proposal.
Diagnostic actions are limited to correcting an input that violates a contract.

| Acceptance | Evidence required |
|---|---|
| No planning surface | The command list, public API and operation catalog contain no planning, proposal, ranking, learning or sizing operation. A removed command fails as unknown. |
| Failure stays a fact | A failed DRC, LVS, PEX or simulation stage reports location, measurement and limit without an edit proposal. |
| No authored repair | No stage turns electrical findings into a repair plan or candidate revision. A runtime spec containing the removed `electricalRepairRevision` kind fails as an unknown executor kind. A caller-authored `PhysicalDesignRequest` is the entry point for a physical change. |
| Catalog is truthful | Every listed operation has a registered executable handler. |

## Design change admission

A design change names its author, run, operation, handler version, input schema,
retained input artifact, exact edit scope and verification requirements. It does not
require a planning problem. The caller submits it through the CLI or the public API.
Both use the same admission and store the admitted bytes as an immutable artifact.

| Input | Expected result |
|---|---|
| Change written by a caller without any Xcircuite generator | Admitted, executed and committed as a candidate revision; main is unchanged |
| Missing author | Decoding fails and nothing is stored |
| Unknown JSON key or duplicate key | Rejected with the key and its location |
| Unregistered operation, wrong handler version or schema | Typed rejection naming the expected and actual value |
| Fewer or different verification requirements than the operation requires | Typed rejection |
| Input artifact absent, altered or over budget | Rejected before the database is opened |
| Stale base revision | Rejected; Xcircuite does not rebase |

Execution applies the admitted change exactly once per scoped operation ID. The
existing commit reconciliation, retention and import rules are unchanged.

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
original CSV before comparing them with a new result.

| Path | Acceptance |
|---|---|
| CSV → comparison → saved report | Inserting collinear samples must preserve duty. Verify crossing fractions, plateaus, repeated timestamps, a single point and report reload in PostLayoutDutyCycleTests. |
| Simulation → comparison → gate | Compare ring oscillator results against independent integration on both original grids. Preserve frequency and gate failure for the same pair. |

Only invocation-local scalar arithmetic changes. The host service requires
linear time and constant extra storage for the measurement. No new state
transition, shared mutable state, lifecycle or persisted field is introduced.

## Parameter sweep

A sweep request lists every point explicitly. Each point assigns a value to exact
instance parameters. Points run in the given order against the same exact base, each
in its own child run and scoped database operation.

The request selects one completion rule: run every point, or stop after the first
point that passes all of its verification requirements. Xcircuite does not generate,
reorder, skip, merge or add points.

| Condition | Evidence required |
|---|---|
| Two valid points | Two outcomes in request order, distinct candidates and unchanged main |
| Point equal to the base | Reported as unchanged, without a candidate; other points still run |
| Point rejected by LVS or simulation | The verdict and its evidence are retained; the next requested point runs |
| Unknown or duplicated target | The whole request fails before the first child run |
| Unknown commit outcome | The sweep stops and reports the point as unresolved |
| Empty point list | Typed rejection |

## Approval identity

Every approval request states the reviewer kind. Neither the CLI nor a decoder
supplies a default. An omission fails before a record is written. A promotion or
release that requires a human reviewer rejects every other kind.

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
commit receipt in place of the actual layout. Execute submitted changes with a
registry holding both verification stages required by the layout facet.

Apply the same caller-pinned assessment to standard mask handoff to LVS.
The runtime must verify every declared layout format and retain the actual
comparison result. Submitting a change against an empty registry must fail with
the unregistered operation key and store nothing.

The runtime spec rejects simultaneous LVS layout netlist and mask inputs, and
simultaneous PEX source path and reference inputs. Report the exact stage and
fields before any execution. The CLI must block DRC without required corpus
evidence, select no tool and retain the rejection in the toolchain manifest.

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

## Design change preflight diagnostics

An integrity check requires the project root of its workspace. Block absent
or different roots before reading. On the matching root, preserve the
workspace verifier's typed integrity findings including expected and actual
digests or byte counts. Rejections identify exact artifact content IDs as
defined by CircuiteFoundation. Logical labels alone do not distinguish
snapshots.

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

The schema 6 assessor must require the exact electrical-signoff operation ID
exported by the electrical domain in standalone, Agent and post-layout coverage.
The standalone verification gate uses that same key. Removal of the operation
must expose missing coverage, including its gate, even if the domain remains.
With an empty registry no operation is executable. The API and CLI must report
the missing registration and test evidence, and must not infer readiness,
execution authority or qualification from declarations.

A readiness diagnostic states its severity, code, message, milestone and the
identifier it describes. It must not name a task to perform. The Agent or a human
decides how to close the reported gap. Reports with an earlier schema are rejected.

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
