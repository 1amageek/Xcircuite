# Profile Execution Composition

## Purpose and Scope

Implemented native CPU composition. Parent: [Xcircuite module](../DESIGN.md).
No children. Own exact profile replay, domain preparation/matching invocation and
retained execution lineage for profile-aware stages. PN5 initially composes Native
CPU SPICE op/DC/transient and native STA; other requested scopes require real
domain coverage or explicit blocked outcomes. No AgentHarness facade is introduced.

## Responsibilities and Boundaries

Resolve mount/provider availability and exact database references; compose the
existing PDK admission/matcher, domain prepared APIs and database profile adapter.
Do not implement domain parsing, configuration hashing, numerical dispatch or
storage/recovery. DesignFlowKernel owns lifecycle/approval/resume policy; this
component supplies exact evidence and explicit failures to that owner.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Module](../DESIGN.md) | parent | Flow artifact resolution and result persistence | Stage composition | Existing manifest handoff remains separate evidence |
| [PDK binding](../../../../../Foundation/PDKKit/Sources/PDKProfileAdmission/Consumption/ExecutionBinding/DESIGN.md) | depends on | Non-overridable source/profile comparison | Exact expectation match | Matched inputs are not numerical/qualification success |
| [CoreSpice](../../../../../Products/CoreSpice/Sources/CoreSpice/NativeExecution/DESIGN.md) | depends on | Native prepared owner and actual numerical output | Simulation | Host stops owning numerical dispatch |
| [STA](../../../../../Products/TimingEngine/Sources/STAEngine/PreparedExecution/DESIGN.md) | depends on | Prepared library/configuration/scenarios | Timing | Preserve strict process/source join |
| [Timing inspection](../../../../../Products/TimingEngine/Sources/TimingPDKProfileInspection/DESIGN.md) | depends on | Actual retained Liberty catalog | Shared parse through replay/execution | Session lifetime must be closed explicitly |
| [PDK DB runtime](../../../../../Integration/PDKDesignDatabaseIntegration/Sources/PDKDesignDatabaseRuntimeAdapter/ProfileRetention/DESIGN.md) | depends on | Exact snapshot reader, fresh replay and separate contribution | Canonical retained claim | Public retained value is not DB authority |
| [Workspace](../../../../../DESIGN_WORKSPACE_ARCHITECTURE.md) | coordinates with | Exact mounts/locks and single-database plans | Canonical state | No implicit latest or cross-database write |
| [Flow kernel](../../../../DesignFlowKernel/DESIGN.md) | depends on | Ledger, terminal state and resume decision | Flow policy | No input success substitutes for approval |

## Architecture

```mermaid
flowchart TD
  Exact[Exact DB revision or explicit standalone profile] --> Read[Read immutable retained definition/claim]
  Read --> Admit[Fresh admission with exact availability]
  Admit --> Prepare[Domain preparation and actual identities]
  Prepare --> Match[PDK scoped projection and execution-source match]
  Match --> Run[Execute same prepared owner]
  Run --> Verify[Bind actual output to prepared identities]
  Verify --> Persist[Persist request, claims, observations and outputs]
  Persist --> Gate[FlowKernel result and policy]
```

## Contracts and Invariants

The profile factories call the prepared public domain contracts directly. Legacy
manifest stages retain their separate runtime paths. Canonical composition registers
both process and profile adapters; profile mutation compilation uses fresh admission,
never the generic decoded-document import compiler.

HE-01: A profile stage request contains explicit requirement/corner IDs, exact
definition/manifest references, retained claim identity, domain typed settings and
condition policy. Database mode also requires database ID, exact revision, profile
facet root and dependency-lock digest. Standalone mode supplies explicit input
bindings and no invented DB authority. Availability/resolution evidence is separate
from semantic identity. Caller expected configuration identity may constrain a
replay; the domain must always compute actual identity independently.

HE-02: Register PDKDatabaseProfileRuntimeAdapter.contribution() explicitly beside
the old process contribution. Read profile state from the authenticated exact
snapshot and compare returned revision/facet root with the requested values.
Copy the required immutable profile/lock state while the snapshot lease is valid;
await close before releasing its lifetime. Resolve exact source availability and
call existing fresh replay. A caller-created PDKDatabaseRetainedProfile is data,
not an authenticated snapshot. Never trust its public fields without the exact
read. No implicit latest revision, mount override of canonical dependency or
decoded-claim-to-admission conversion is allowed.

HE-03: Create scoped inspector/accounting owners, freshly admit, then obtain actual
domain preparation. The circuit root and design/constraints/parasitic inputs are
outside the PDK source subset but inside full execution provenance. Their active
PDK include entries retain actual parent/context. Build PDKConsumerRequirement
with the domain-computed configuration identity; project explicit requirements and
invoke the EB/CP matcher using domain observations. Expected projection data cannot
supply actual sources, parameters, mappings, selected raw condition or runtime PVT.
Retain all exact owner objects through completion; perform no second source read
or parse to generate an apparently matching claim.

HE-04: Persist an immutable domain preparation observation artifact and the matched
input claim before numerical dispatch. Its domainEvidenceReference authenticates
that preparation observation, not a completed run. Execute exactly that prepared
owner. Verify the output retains its full input/configuration identities, actual
schedule and completed domain status. Persist the result and actual model/run
receipts separately, joined to the preparation/binding identities. An input match
or declared model inventory cannot be promoted to executed-model coverage.

HE-05: Simulation lineage changes from one root reference to the exact ordered
full input table plus occurrence/context graph identity. Capture-backed references
are producer-defined roles; retained inputs are not relabeled output artifacts.
Repeated occurrences may share bytes but remain distinct provenance records.
STA retains manifest/libraries/design/SDC/optional SPEF plus actual config and
characterization selection. Hash/count and producer-lineage checks cover every
persisted preparation/result artifact. Store under one run/candidate identity;
partial persistence is failure and publishes no successful stage gate.

HE-06: Resume reopens the same authoritative revision/facet/lock, resolves exact
content, freshly admits, prepares the retained typed request and recomputes actual
input/configuration/selection/binding identities. Reuse evidence only if all match
the retained supported schema/algorithm scope and all required artifacts verify.
The pre-resumer check covers every retained completed profile record, including
a blocked result held for content-bound human approval; successful profile stages
without a record refuse. FlowKernel status alone is not the reuse authority.
Changed include bytes, inherited parameters, section, selected corner, config,
semantic dependencies or algorithm invalidate reuse explicitly. Changed availability
alone may change resolution-evidence digest while semantic identities remain equal.
FlowKernel decides a new verification/candidate action; no silent rerun/overwrite
or compatibility default repairs an obsolete record.

HE-07: Canonical profile ingestion remains an explicit single-database immutable
plan/submit operation using the existing ingester and actual admitted owner.
Retain exact existing input-role references and all selected source bindings.
Run preparation/consumption/results are immutable artifacts in the existing ledger;
this sprint does not add a second canonical consumption facet, dependency lock or
database implementation. Unknown mutation outcome uses existing reconciliation,
not a second write. Record-only domain condition policy is an explicit scope,
never implied production/nominal-condition assurance.

Canonical registration uses `ProfileRegistrationRequest` schema 1 and the existing
`canonical.replace.pdk.profile` operation/input schema. The factory accepts an input
reader with `ProfileMutationSourceRootProviding`: its root is authorization to read
exact local source bindings, not proof of admission. WorkspaceStore provides this
capability; a reader without it receives typed authority refusal during compilation.
The compiler checks exact base revision/schema/lock/semantic graph, bounded verified
request bytes, fresh SPICE/Liberty admission, the required profile identity, then calls
the existing ingester with the actual admitted closure. It does not accept a database
retained-profile value or database-mode request as canonical registration evidence.

| Owner | Assumption | Guarantee |
|---|---|---|
| Source-root provider | Host grants local source access | Availability root only |
| Profile compiler | Exact base snapshot and schema-bound request | Fresh admitted owner and one immutable profile plan |
| Existing candidate executor/registry | Authenticated handle and registered operation | Existing submit/reconciliation; review and approval remain required |
| Profile stage | Exact authenticated snapshot | Close snapshot, fresh replay, prepare/match, same-owner execution |

Profile registration has no flow-stage verification requirement: its guarantee is
input-domain admission, not a numerical run or signoff. The existing human-review
and human-approval requirements remain in its registration and candidate proposal.
Registration does not promote a candidate revision or waive these requirements.

Host interfaces are deliberately domain-specific: a profile simulation
stage depends on SPICESimulationPreparing, SPICENativePreparing and
SPICENativeExecuting; timing depends on STAExecutionPreparing and
STAPreparedExecuting. Profile reads/replay depend on the existing
PDKDatabaseProfileReading/Replaying protocols. Resolver/read/persist interfaces
remain the current host contracts. No additional universal execution service is
required; this directory owns their composition and tests.

## Runtime Flows

The diagram is causal stage execution, not new FlowKernel lifecycle states.
Any read/admission/preparation/match failure prevents dispatch. Cancellation joins
active domain work and awaited resource/session closure before returning. Execution
or persistence failure records its precise phase and available immutable artifacts,
but cannot publish a completed domain/flow gate. Cleanup failure propagates through
existing typed host error handling and is not dropped by fire-and-forget tasks.

## State, Ownership, and Lifecycle

Snapshot/read sessions have scoped leases. Admission owns captured input backing;
domain preparation owns parsed/lowered/configuration state; matched consumption
retains its projection and new stage storage; numerical run owns mutable workspace.
The host retains each until its publication boundary and awaits async closure.
Persistent DB state stays in DesignDatabase; `.xcircuite` owns mounts/availability
and run metadata only. No callback or I/O runs inside resource-accountant locks.

## Failure, Concurrency, and Constraints

Host errors preserve lower typed causes and identify exact-reference/facet/lock,
profile mismatch, entry/context, preparation/config, output-lineage, unsupported
coverage, cancellation, cleanup and persistence failures. Resource policies are
explicit per owner: DB query/document/page bounds, PDK shared invocation budget,
stage/domain preparation budget, numerical limits and artifact write bounds.
The existing DB profile JSON codec checks output size after encoding; its proof is
bounded document I/O, not cooperative allocation admission. Do not generalize it.
No new numeric quotas or operating ranges are guessed in this design.
Native CPU/SQLite scope is distinct from Metal, external backend and WASM/Embedded.

### Failure Publication Contract

The Host owns `ProfileExecutionFailure` schema 1 and its phase and ordered cause
records. Each cause has a stable code and a string-keyed context; diagnostic text
is for humans and is never parsed to classify a failure. Known Host, SPICE and STA
error families explicitly covered by the classifier are translated at this boundary,
including their nested causes. These families are Host/workspace, SPICE exact/
prepared/native/numerical, STA prepared/timing/Liberty, and PDK admission/
consumption/resource/value. An unrecognized lower or provider error is explicitly `PROFILE_UNCLASSIFIED_CAUSE`; it
must not impersonate a known semantic failure. The existing `FlowDiagnostic.code`
projects the most specific classified cause code, retaining an unclassified leaf
explicitly in the cause chain. The typed failure artifact supplies the phase,
cause context and any intermediate artifact bindings through the existing verified
artifact API. Helper failures retain successfully persisted bindings before they
escape; publication merges those bindings into the stage result.
MOS resolution/schema, numerical preparation and consuming binding failures are
classified by typed case with their exact symbol/invocation/release/parameter context.
The source-intake resolution wrapper retains both its semantic failure and any
underlying resource failure as ordered causes. IC evaluation retains the source node
name and its nested evaluator cause. Fresh-resolution requirements and compiled
identity mismatches have distinct codes; none is translated to a generic numerical
failure or successful fallback. Failure classifier regression tests cover these
nested chains and the projected terminal diagnostic.

No DesignFlowKernel schema or dependency contract changes.

| Boundary | Owner / failure phase | Publication guarantee |
|---|---|---|
| Load and validate request | Host / requestLoading | No numerical dispatch |
| Admit and prepare actual inputs | Host / preparation | Preserve lower cause codes and context |
| Retain request and source bytes | Host / inputPersistence | Preserve available immutable evidence |
| Store preparation, match, store claim | Host / preparationPersistence, consumptionMatching, claimPersistence | Record the operation that actually failed |
| Execute, validate output, retain output/record | Host / numericalExecution, outputValidation, outputPersistence, recordPersistence | A dispatched failure is failed, not blocked |
| Check final artifact integrity | Host / integrityVerification | Both stage status and stage-named gate fail together |
| Publish failure evidence | Host / failurePersistence | Await publication; a typed publication error retains primary and publication failures |

The failure JSON is immutable and its file name includes its content digest.
Distinct failed attempts can therefore retain distinct reasons without overwriting
or conflicting with a prior failure artifact. Identical repeated failures reuse
the same exact content. Failure publication does not create an execution-completion
record and is not profile reuse authority. Existing cancellation exceptions continue
to propagate and resource/session closure remains awaited.

Both profile executors use the same verdict/publication owner. A blocked failure
has a blocked stage-named gate; a dispatched or integrity failure has a failed
stage-named gate. A passed stage-named gate requires final artifact integrity.

## Verification and Change Impact

The dedicated [ProfileExecutionTests](../../../Tests/ProfileExecutionTests/DESIGN.md) standard shard depends on host composition;
it runs real public APIs/CLI on small deterministic fixtures, without the broad
qualification test product. Prove actual transient IC waveform, stimulus/supply
distinction, distinct STA corner delays, full include lineage, wrong context/section/
config refusal before a spy's dispatch, output identity tampering, SQLite close/reopen
with fresh admission, wrong revision/root/lock, changed include and config on resume,
relocation with stable semantic identity, missing retained artifact and cancellation.
Normal-graph execution is required after dependency adoption; override proof is
explicitly temporary and does not establish that integration.

Host retained profile-run/consumption records receive a new required schema-1
document and exact artifact bindings; existing flow runtime-spec/result schemas
advance wherever those fields are added. No reader defaults absent new fields.
STA's v4 request/result migration is domain-owned. Process/profile DB facets retain
their existing independent v1 schemas because no canonical state contract changes.
Inventory/help/CLI readers and standard test shard selection migrate together.

The Host request reader discovers path inputs through bounded secure source capture before hashing or materialization. Its explicit request ceiling is 16 MiB; accounting ceilings derive from that byte ceiling, with 4 KiB pages and a 30 second read scope. Exact artifact and stage-selected request inputs use the same bounded capture. STA non-PDK inputs are captured once with a per-reference byte ceiling before preparation and are served from immutable retained bytes. Preparation records read algorithm and solver implementation identities from the actual domain prepared owner. The native simulation output and model receipts have domain-internal constructors; this sealed output guarantee composes with the Host exact identity/completion checks.

## S4 Native Owner Adoption

Profile preparation retains the immutable SPICENativeSimulationRecord and a Host-only
Sendable transport holder. The holder owns Mutex<PreparedNativeSPICESimulation?>;
synchronous take consumes Optional.take exactly once and fails on a second take.
TaskGroup transports only the holder and immutable evidence. Numerical execution
runs outside the lock, consumes the owner, and all later comparisons read the record.
Flow cancellation still cancels and joins the operation task. Resume freshly prepares
and matches exact source/profile/configuration evidence before the existing resumer;
neither preparation receipts nor retained records confer execution or approval authority.

Source declaration inventory, checked per-instance MOS selection, and completed
numerical receipts are separate evidence. Selection inspection uses the exact retained
LoweredCircuit snapshot and selected parsed origin; Host joins capture/occurrence IDs
to the admitted source graph. No model-name lookup substitutes for an origin. MOS
profile, seed, resolution and preparation ceilings are explicit serialized settings.

Focused owner tests cover duplicate take and drop; profile tests cover selected source
join, numerical completion, cancellation and fresh resume refusal.

### Frontend and IO transform budgets

ProfileSPICESettings persists a caller-configurable maximumFrontendRetainedBytes
with a 16 MiB default, separate from the IO settings/schedule transform ceiling.
The default maximumTransformBytes is 128 MiB, matching the existing named temporary
resource ceiling. Existing live and temporary resource budgets remain 128 MiB;
explicit transform and frontend settings retain their exact values. MOSResolutionLimits
validates positive frontend limits, and source-accounted resource admission enforces
actual simultaneous retention and temporary capacity. Raising one ceiling does not
raise the resource budget or guarantee that a larger source is admissible.

ProfileFailureTests.realNumericalBudgetFailureCarriesLimitContext proves that the
default small source reaches numerical execution. Frontend-limit regressions require
small frontend capacity and oversized envelope requests to fail with their original
typed resolution/resource causes, while settings retain explicit caller limits.

The named defaultMaximumSavedScalars remains 524,288 and explicit scalar ceilings
remain persisted unchanged. They bound accepted numerical output, not eager storage
requests. Native resource ownership and incremental capacity admission are defined
by [CoreSpice NativeExecution](../../../../../Products/CoreSpice/Sources/CoreSpice/NativeExecution/DESIGN.md).
Host supplies its existing shared live/temporary and native byte ceilings without
raising them from a scalar ceiling. Preparation is retained once; accepted result
capacity and projected waveforms retain the same native lease. Actual simultaneous
capacity must still fit the shared budget.

ProfileNativeOwnerTests executes the selected MOS with both default and larger
scalar ceilings, then independently drives a growing RC trace into a tight shared
live-byte ceiling. The latter must fail during numerical execution with the
original storageLimit cause. A permissive scalar ceiling cannot raise that budget.
Compare the same RC trace and scalar ceiling at 100 and 64 MiB. The former
must complete, the latter must refuse result growth after preparation.
With a million-scalar limit, separately require rejection of the next saved
point. Allow enough steps, solves and iterations to reach both limits.
Keep the original default-solve cases to check earlier solve admission.

### Compact model admission

Profile preparation consumes the same CoreSpice model selection as ordinary
simulation. Unbound compact model cards produce MOS_OSDI_BINDING_REQUIRED
with level, version and the available source path and line. Schema-only
errors carry the requested level and version. A rejected request cannot
produce a prepared owner or a successful record. Historical native BSIM
receipts remain specific to the retired backend.
ProfileNativeOwnerTests retains the original level 49 family lookup through
the included source. The pinned ngspice profile examines the family in
reverse declaration order. Require the binding failure to identify the
first examined card before geometry selection, including its version,
registered source key and declaration line. The independent
level 1 transport test uses an exact model name and proves no bin selection.

SPICESimulationCapacityError is an owned preparation refusal. Its element case
publishes SPICE_ELEMENT_CAPACITY_EXCEEDED with boundary, limit and requested;
its byte case publishes SPICE_TRANSFORM_CAPACITY_EXCEEDED with limit and requested.
The existing SPICE_RESOURCE_FAILED wrapper is retained. No message parsing,
quota increase or numerical dispatch is used to classify an admission failure.
ProfileFailureTests verifies every typed boundary and actual persisted refusal
artifacts, blocked gates and absence of completed numerical artifacts.

### Explicit diode and temperature execution policy

ProfileSPICESettings retains the exact diode input profile, preparation byte/work
ceilings, permitted analysis-capability bits, ambient/nominal fallback temperatures
and optional caller overrides. Fresh preparation and same-run replay use these
values unchanged. The selected numerical analysis determines its required diode
capabilities; insufficient caller capabilities refuse before numerical dispatch.
Source-resolved temperature values supply both model resolution and native
preparation. The Host selects genericDiodeV1 as its named default to preserve the previously
executable breakdown, depletion-charge and diffusion-charge source scope. No profile selection confers qualification.

| Boundary | Owner | Evidence |
|---|---|---|
| Typed settings | Host | JSON round trip retains caller policy and bounds |
| Resolution | CoreSpice lowering | Resolved typed diode and temperature environment |
| Native preparation | CoreSpice | Exact receipt and required-analysis admission |
| Cancellation | Host stage | Watchdog cancels the token passed to active native work and joins its task |
| Replay | Host | Fresh same-settings preparation recomputes the retained configuration identity |

The copyable transport owner retains the same Mutex-protected single-use native
owner on Native Host. There are no WASM or Embedded branches in this host-only
component. Cancellation token state remains owned by CoreSpice's public token;
Host executes neither callbacks nor numerical work inside its owner lock.

### Schema-1 settings compatibility

The prior pinned CoreSpice revision f2bd5861610cfc10aae2395d287b0c6a5789c6ed
lowered diodes through the generic descriptor without a typed diode profile.
Existing schema-1 OP/DC/transient settings, including non-diode requests, remain
decodable. Only a wholly absent new diode/nominal-temperature field group selects
the named legacyStandard policy; every original caller field, including ambient
fallback temperature, retains its decoded value. If any new policy key is present,
the six required policy fields must decode, and present optional override keys
must contain a Double. Null, malformed and partial policy groups refuse. Encoding
retains every required policy field and each supplied override.

The named legacy policy selects genericDiodeV1 and nominal fallback 27 Celsius;
it does not assert that the prior untyped implementation selected that named
profile. Its supported feature scope follows the actual prior descriptor path.
The stricter lower-owned schema and explicit preparation refusal still apply.
This input decoding compatibility does not grant retained output reuse: replay
recomputes current configuration/input identities and refuses obsolete evidence.

### Global condition provenance and typed resolution failures

The frontend root sequence retains binding, program and global temperature
condition visits in its original order. A condition visit stores ambient/nominal
and its actual optional program ID; it has no invocation or lexical scope.
Binding/program visits retain their existing numeric IDs and invocation values.
Their decoder continues to require those IDs, while only condition visits permit
an absent program ID. No absent coordinate is represented by a zero identifier.

Condition-cycle, invalid-temperature, environment-unavailable, reserved-parameter
and unsupported-scalar-variable failures retain separate stable resolution cause
codes. Condition failures retain ambient/nominal context, symbol failures retain
the exact symbol ID, and invalid temperature retains the nested typed temperature
cause. Existing failure codes and meanings remain unchanged.

### Native failure classification

Native preparation and execution preserve distinct OSDI failure codes.
Cleanup appends the secondary failure after the primary failure. Classification
has no authority to close or retry a retained execution. Pole-zero errors
carry instance and reason. Unknown transient error-control variables carry
their node or branch identity. These are refusal records only.

The schema-1 simulation profile represents OP, DC and transient schedules.
Reject every other selected analysis with PROFILE_UNSUPPORTED_SCOPE before
native owner construction. The ordinary engine owns its own analysis surface.
