# Xcircuite Module

## Purpose and Scope

Compose exact domain inputs with host flow execution. Parent:
[Xcircuite package](../../DESIGN.md). Child: [TimingSTA](TimingSTA/DESIGN.md).
Child: [PEX](PEX/DESIGN.md). Child: [LayoutCommand](LayoutCommand/DESIGN.md).
Child: [ElectricalStandardLayout](ElectricalStandardLayout/DESIGN.md).
Child: [PhysicalStageImport](PhysicalStageImport/DESIGN.md).
Child: [ProfileExecution](ProfileExecution/DESIGN.md).
Other existing host composition remains under the parent package contract.
Child: [ReleaseExactFacts](ReleaseExactFacts/DESIGN.md) owns authenticated release observations and held snapshot lifetime.

## Responsibilities and Boundaries

Own runtime-spec composition, artifact resolution and domain stage adapters.
Domain engines own algorithms, semantic input admission and raw observations.
DesignFlowKernel owns flow lifecycle, approval and resume.

SimulationGoldenCorpusRunner translates typed model resolution errors into
the [corpus diagnostics](../../SPEC.md#golden-corpus-diagnostics) used by
assessment. The translation is local to the failing case and retains the
original diagnostics. The simulator owns parameter resolution.

Golden and post-layout comparisons share the
[waveform grid contract](../../SPEC.md#waveform-comparison-grid).
WaveformCSVGridAligner walks both sorted axes once and stores at most one
bracket per reference point. WaveformCSV evaluates a bracket in constant
space. Both operate on invocation-local values. A skipped sample reduces
coverage and each service rejects the gate.

The host comparison service owns [elapsed-time duty measurement](../../SPEC.md).
It uses the original pre- and post-layout grids independently of grid alignment
for voltage deltas. The saved optional duty fraction feeds the PEX planning
objective. A missing fraction remains absent from objective evidence.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Exact host input and artifact identity | Host composition | Stage wiring is not process qualification |
| [ToolQualification](../../../../Foundation/ToolQualification/DESIGN.md) | depends on | Declared execution identity in ToolEnvironment | Retained record admission | Declared identity does not independently qualify an image |
| [PEXCore](../../../../Products/PEXEngine/Sources/PEXCore/DESIGN.md) | depends on | Typed process-profile capture roles | Qualification input authority | Captured paths and logical IDs do not substitute for semantic roles |
| [PEXPersistence](../../../../Products/PEXEngine/Sources/PEXPersistence/DESIGN.md) | depends on | Exact-role record lookup and canonical manifest encoding | Retained evidence comparison | Byte integrity remains checked through the retained artifact reader |
| [ElectricalModel](../../../../Products/PEXEngine/Sources/PEXCore/ElectricalModel/DESIGN.md) | depends on | Validated model selection and normalized domain digest | Native qualification catalog membership | The digest is numerical identity, not independent qualification |
| [NativeBackend](../../../../Products/PEXEngine/Sources/PEXAdapters/NativeBackend/DESIGN.md) | depends on | Typed topology evidence and measured execution image | Actual native model and law | Host admission does not recompute extraction |
| [TimingSTA](TimingSTA/DESIGN.md) | child | Explicit source/corner mapping | STA request composition | Global corners do not imply library support |
| [PEX](PEX/DESIGN.md) | child | Exact native input capture and PEX stage execution | Native flow composition | Native configuration expected identity is separately bound |
| [LayoutCommand](LayoutCommand/DESIGN.md) | child | Exact producer artifact admission | Native layout flow composition | Logical IDs do not replace producer roles |
| [ElectricalStandardLayout](ElectricalStandardLayout/DESIGN.md) | child | Actual route width and lossless square-cap projection | Electrical preparation | Unknown dimensions cannot be supplied by configuration |
| [PhysicalStageImport](PhysicalStageImport/DESIGN.md) | child | Exact physical import and explicit candidate retention | Canonical candidate composition | Raw observations and qualification remain external |
| [ProfileExecution](ProfileExecution/DESIGN.md) | child | Prepared execution, full consumption lineage and exact replay | Profile-aware host composition | Native CPU scope; canonical ingestion is a separate explicit mutation |

## Architecture

```text
Runtime spec -> validated domain stage adapter -> exact artifact resolver
    -> domain request / engine -> retained request, result and flow gate
```

## Contracts and Invariants

### Exact PDK manifest handoff

PDK validation, view, rule and oracle adapters resolve a complete flow binding and
call [PDKManifestLoading](../../../../Foundation/PDKKit/Sources/PDKDiscovery/ManifestLoading/DESIGN.md)
`loadExact` with that reference and availability. They preserve producer role,
kind, format, digest and byte count. Path inputs discover identity once through
the host resolver; already-bound inputs retain upstream identity. Loader failure
prevents engine invocation and successful artifacts. The domain engine retains
its own exact input admission; host capture does not establish qualification.

An explicitly replaced PhysicalDesign PDK is loaded exactly and its process/version
must match the template before rebuilding the schema-7 request. Unchanged PDK
bindings retain the template reference and locator. Snapshot/source compatibility
remains the domain owner's responsibility. Tests must exercise actual native stage
execution, retained provenance, output-role inputs, source mismatch refusal and
replacement metadata mismatch before engine invocation.

### Required case-bound qualification handoff

[ToolQualification](../../../../Foundation/ToolQualification/DESIGN.md) owns original-case
joins, derived model coverage and criterion admission. The host retains every
referenced declaration/input, primary/oracle execution output, selected-model
receipt and criterion required by that contract. Qualification stages delegate
semantic checks and do not recreate model IDs from requested profiles or tags.
Admission and release assembly require an independently rebuilt record; omitted
nested references or obsolete schemas fail explicitly. Physical criteria remain
domain/application-owned, and no flow waiver or human approval repairs missing
qualification scope. Current records lack these complete bindings; this section
defines the migration target, not already verified production qualification.

Native timing release intake distinguishes ordinary analytical completion from
production scope. [TimingEngine cap-load reduction](../../../../Products/TimingEngine/Sources/TimingCore/ParasiticReduction/DESIGN.md)
and its native STA/SI contracts own the approximation and retained loss evidence.
Explicit non-distributed reduction evidence does not satisfy the distributed
analysis required by production timing/crosstalk release axes, regardless of
producer. Results from `timing.sta` and `timing.signal-integrity` remain
outside that scope even when the reduction evidence is omitted.
The release assembler emits blocked evidence with an explicit scope reason,
including when the retained loss inventory is empty or reduction evidence is
omitted. Scope admission precedes execution-status evaluation: failed numerical
results cannot turn scope insufficiency into a waivable finding.
Missing qualification scope is not a numerical finding and cannot use
the failed-evidence waiver path. Policy ID and algorithm version remain separate
identities. Ordinary Flow completion and violation gates, and existing external
producer admission with no reduction evidence, retain their contracts. The host does not implement an RC
solver or infer qualification from a warning. Behavioral proof belongs to
[ReleaseTimingScopeAdmissionTests](../../Tests/ReleaseTimingScopeAdmissionTests/DESIGN.md).

Domain source identities survive host artifact rebinding. Component-owned
admission applies both to runtime-spec validation and direct execution. Domain
semantic failures remain explicit blocked results and cannot pass a flow gate.
Native electrical runtime composition injects the workspace artifact root ID into
the public verified filesystem reader and local output store. Bound references
retain their exact identity and availability; the standalone engine default root
is not authority for host artifacts. Both signoff and corpus factories use this
explicit host root. Developer callers inject the same public reader into source
extraction; no location or digest is inferred from an artifact name.

For external PEX selections with an explicit nonblank executable path and an
expected producer build, the descriptor retains that path and executable SHA-256
as an executable ToolAsset in its environment. Qualification record attachment
compares this declared image identity through the existing exact environment
comparison; a record for another build cannot qualify the current selection.
This performs no executable I/O. PEXEngine remains responsible for executable
admission and measured producer comparison. In-process and unresolved selections
do not acquire invented executable assets or additional qualification claims.
All PEX selections also retain their exact expected producer through the public
ToolEnvironment execution identity contract. Existing record attachment rejects
a missing or mismatched retained producer when the current selection declares
one, including native selections without an executable path. This comparison
adds no image I/O; the native engine remains the measured-producer authority.

Native PEX release evidence admission binds the retained request to the existing
qualification identity artifacts. The request profile ID must equal the qualified
profile ID. Exactly one available process-profile view record must retain the
typed `requiredView(PEXProcessProfileReference.qualificationProfileViewRole)` role;
its retained SHA-256 must equal the qualified process-profile digest. This reserved
view captures the actual profile source bytes, including when a primary deck
aliases the same source. Missing authority is an explicit contract violation.
No original input path is reopened by release admission.

The qualification's exact rule-deck artifact is a retained `TechnologyIR` model
catalog. Its raw digest retains the existing `deckDigest` meaning. For every
requested native corner, the successful canonical IR and exactly one typed native
topology record must agree on the explicit law, which must equal the qualified
algorithm version. Validated catalog selection must have the same normalized
model domain digest as the actual topology model. Declared native calibration
references and available captured calibration records must have equal ID sets;
each actual model's exact calibration IDs must belong to that set. Retained retry
may preserve unused parent-corner calibrations without qualifying those as active
numerical operators. This binds
law, SI parameters, coefficients, process, PVT, reference and calibration identity
without introducing a layout-dependent qualification hash. Catalog membership
permits different layouts and requested subsets of its qualified corners.

Raw PEX coverage preserves each manifest record's full reference and its actual
optional producer. Source inputs may have no execution producer; every execution
output and the manifest must retain the actual result producer. Native topology
also binds its measured image, invocation and environment to canonical provenance.
Retained manifest bytes must equal the public persistence owner's encoding of the
live result manifest. This preserves its existing ISO-8601 wire precision without
comparing decoded second-precision dates with live fractional timestamps or
duplicating a manifest codec in the host.
This admission is release-only and does not change ordinary analytical execution
or impose native model semantics on external backends.

Native simulation resolves SPICEAnalysisOptions once per parsed invocation. Its
resolved geometry, noise and temperature intent, explicit MOS/diode profiles and
native numerical limits compose one admission; initial binding, every DC sweep
rebind and seeded Monte Carlo lower/bind use that same resolved policy and
conditions. Native noise comes from the selected analysis. Legacy model
resolution and preparation option refusals propagate as typed failures. Failed
admission cannot publish a successful waveform or execution record.

Retained artifact roles and materialization are separate identities. A stage preserves
unique logical IDs and every truthful full reference. Multiple role bindings may
share one physical availability only when their exact content ArtifactID and producer
agree. Conflicting digest, byte count or producer is a typed failure. Manifest coverage
checks each declared PEX reference and producer; it does not infer a role from the
first binding at a path.

Exact-reference reads count distinct availability and producer pairs. Logical aliases
at the same pair resolve to one byte source; different locations or producers remain
ambiguous. Saving a retained ledger preserves each existing immutable binding,
including every alias. Adding a role at an existing availability requires the same
content and producer. Approval and resume preserve these bindings without source
recapture or per-role file copies.

## Runtime Flows

Runtime spec declares inputs and constructs stage executors. Each adapter resolves
verified input identities, records the request, invokes the domain engine and
retains the result for the ledger. Approval/resume consumes exact retained state.

```mermaid
flowchart LR
  Request[Retained PEX request] --> Profile[Typed captured profile view]
  Profile --> Scope[Qualified profile identity]
  Deck[Exact qualified rule-deck bytes] --> Catalog[Validated TechnologyIR catalog]
  Catalog --> Model[Per-corner normalized model identity]
  Topology[Retained native topology] --> Model
  Topology --> Image[Actual image / invocation / environment]
  Topology --> Law[Explicit law = IR nativeLaw = qualified algorithm]
  Model --> Admission[Release evidence admission]
  Image --> Admission
  Law --> Admission
  Scope --> Admission
```

## State, Ownership, and Lifecycle

Stage configuration is value state. Workspace infrastructure owns artifact
materialization and run lifetime; engines own domain analysis state.
PEX release admission verifies all raw bindings through the retained reader, then
holds only topology and canonical IR bytes for numerical comparison. Large source
layout and calibration captures are released after verification rather than kept
in a second evidence collection. No original input availability is required.

## Failure, Concurrency, and Constraints

Cancellation remains a flow cancellation. Input, domain and integrity failures
remain observable. Adapters do not invent source mappings or unverified defaults.
Workspace artifact verification preserves the reader's structured integrity
issues, including byte-count and digest mismatches; other access failures remain
unreadable-file issues. Callers can distinguish corrupted bytes from unavailable
storage without parsing diagnostic text.

## Verification and Change Impact

Component tests own exact request/result behavior. Runtime-spec input and executor
coverage tests verify composition and serialization. A component input change
requires updating its explicit runtime fixtures and typed callers.

[ReleasePEXQualificationTests](../../Tests/XcircuiteTests/ReleasePEXQualificationTests.swift)
executes the actual native API and retains exact manifest references with unchanged
source producers. Its positive path removes original inputs before release
admission; negatives distinguish missing or wrong profile authority, law, model,
calibration identity and output ownership. These tests prove qualification binding,
not the independent physical accuracy or issuance of a production qualification.
Lower capture-role or model-identity changes require rechecking this admission and
the release assembler's exact qualification-artifact lookup.

[XcircuiteQualificationExecutableBindingTests](../../Tests/XcircuiteTests/XcircuiteQualificationExecutableBindingTests.swift)
checks old-image record admission followed by typed rejection when the same path
and version request a different actual image digest. Existing qualification record
integration tests cover record attachment and unqualified binding behavior. These
are trust binding fixtures, not independent process or foundry qualification.

[XcircuiteQualificationNativeImageBindingTests](../../Tests/XcircuiteTests/XcircuiteQualificationNativeImageBindingTests.swift)
uses the public native image measurement to reject a conflicting declared record
build and an absent record producer without inventing an executable asset. Its
positive precondition is record adoption, not native process qualification.

[BSIM4SimulationCompositionTests](../../Tests/XcircuiteTests/BSIM4SimulationCompositionTests.swift)
checks source-located rejection of unbound compact models, the retired stress
option, and separate elementary device execution. Historical built-in BSIM
measurements cannot qualify an OSDI model. Changes to those factories require rechecking all host bind paths.

[Managed database providers](../XcircuiteDatabaseProviders/DESIGN.md) own participating local backing leases and qualified container transfer; this module consumes that public contract.

### Sample-process inverter characterization proof

[`PhysicalInverterCharacterizationFixture`](../../Tests/PhysicalInverterCharacterizationTests/DESIGN.md)
in its isolated test module owns a nominal,
nonproduction characterization of the unchanged
[`PhysicalInverterMasterFixture`](../../Tests/PhysicalInverterTestSupport/DESIGN.md)
four-port INV and its W=2 um/L=0.18 um transistors. The explicit Level1 analytical
coefficients come from CoreSpice's C16 CMOS transient fixture; they do not represent
a foundry model. CoreSpice owns the model equations, preparation, transient work
budget and measurement interpolation: see [CoreSpiceAnalysis](../../../../Products/CoreSpice/Sources/CoreSpiceAnalysis/DESIGN.md).

```text
captured original master + explicit model + finite grid/policy
    -> fresh compiled/bound circuit per single-edge run
    -> bounded transient -> directed crossings -> retained waveform/measurements
    -> all eight complete runs -> same INV Liberty + completed manifest
```

The fixture admits two input slews, two loads and both edge polarities. Input and
output 50% crossings are measured independently through the public `when` API;
their signed difference is retained without clamping. Input and output transition
axes use actual 20%-80% measurements. Every table value maps to a completed run.
The public characterized-library gate also admits the retained tables and evaluates
both polarities at an interior operating point; negative measured delays remain
signed evidence and cannot be presented as usable propagation data when that gate rejects them.
All source decks, model/master bytes, policies, actual work statistics, waveforms,
measurements and Liberty bytes have retained digests. The caller supplies the
consumed CoreSpice source revision (`LSI_CHARACTERIZATION_CORESPICE_REVISION` for
the tests); the build/source-cohort proof owns its correspondence to compiled code.
Availability paths do not enter the semantic identity.

Finite source, artifact and per-run work ceilings belong to this fixture and are
checked before publication. The entire result directory is staged then renamed
only after all runs, integrity checks and cancellation checks succeed. Failure or
cancellation never publishes a completed Liberty. Unique temporary roots isolate
test runs; each run owns fresh bound devices and a solver. A representative run
precedes the grid to measure actual time and budget consumption. These CPU-only
fixtures prove input/model/table correspondence and typed failure behavior, not
production characterization, PDK qualification, GPU execution or physical accuracy.

### LVS request input identity adaptation

The host LVS adapter owns the translation from flow declaration IDs to the
LVSEngine request-slot IDs defined by [LVSEngine](../../../../Products/LVSEngine/DESIGN.md).
It preserves each content identity, kind, format, producer and local materialization.
Flow consumption retains the original exact references and schematic-first order.
The domain source ledger requires input-role references; the adapter creates an
explicit input-purpose alias for each domain slot, including upstream output-role
references, without changing ArtifactID or availability. Domain request bindings and
provenance use the domain owner's layout-netlist/layout/schematic/optional-input
order and slot names. Validation checks correspondence across these two orders
through the explicit slot and input-purpose mapping without relaxing
content/producer integrity. Actual numeric-candidate and direct LVS flow tests
must execute the engine with arbitrary flow IDs and reject changed materializations.

### Exact PDK profile handoff

Runtime schema 8 adds `profileSimulation` and `profileSTA` executor entries alongside the exact manifest handoff. The direct
child [ProfileExecution](ProfileExecution/DESIGN.md) owns stage composition,
prepared-input lineage, persistence and exact replay. PDK owns selected-source
admission/matching; domains own actual semantics/configuration/execution. Numerical
capability, qualification, approval and release retain their current authorities.
The dedicated [ProfileExecutionTests](../../Tests/ProfileExecutionTests/DESIGN.md) owns Host behavioral evidence. Atomic resume admission precedes fresh preparation and successful-stage reuse.

### S4 Common Native Simulation Owner

CoreSpiceSimulationEngine uses one CompiledNetlist and one exclusive frontend session
per evaluation run. Options and only the selected analysis consume shared scalar slots.
NativeCircuitPreparer alone prepares MOS, allocates topology, compiles and binds.
Concrete consuming Analysis operations preserve OP/DC/transient/AC/noise/TF/PZ/Fourier;
DC source-only updates retain the same MOS cold setup. Monte Carlo reuses immutable
compilation with fresh seed/session/graph/native owner for each run. MOS sensitivity
requires fresh resolution and follows the domain typed refusal rather than stale receipts.
The Host-selected CoreSpiceExecutionPolicy owns finite operational budgets and a
recorded deterministic input profile/seed; these are not numerical qualification.

The ordinary simulation executor projects typed preparation capacity and
transient limit failures to the corresponding profile classifier codes.
The same code reaches the simulation gate and the stage, so DesignFlowKernel
can apply its existing exact-code retry policy. The projection is stateless,
inspects at most one numerical wrapper and never parses diagnostic text.
No resource ceiling, cancellation checkpoint, retry state or ledger schema
changes. SimulationFlowStageExecutorTests owns the persisted attempt checks.

### Source node voltage admission

The ordinary caller resolves initial conditions and node sets from canonical scalar
slots after circuit lowering and before consuming the same evaluation session.
Component operands, IC and nodeset expressions share one memo and random stream.
UIC transient applies exact initial node voltages. OP/DC apply node sets as Newton
guesses; ordinary transient applies them to its DC initialization. Initial conditions
without UIC and node sets on other analyses fail explicitly after expression evaluation.
Node sets with UIC also fail with the IO unsupportedCapability cause because UIC
skips the DC stage that applies those guesses; expressions still resolve before this
policy check, so undefined parameters keep their original typed failure.
Host Monte Carlo repeats this admission in each fresh sample session. Source errors
retain the IO node-voltage error and underlying typed evaluation cause.

The caller regression suites exercise UIC initial voltage, undefined IC and nodeset,
shared component-to-IC random order, and caller lifecycle cleanup. The source review
counterexample is retained in the task verification artifacts; runtime RED was not
executed while numerical dependencies were mutable. Public-path GREEN is required.

Child: [ActualCellStages](ActualCellStages/DESIGN.md) owns current Runtime composition.

### Exact resume admission

Candidate publication can create a ledger before its first verification plan.
The separate `admitRunInitialStart(_:expectedRevision:)` operation admits only a
`created` ledger without a plan or retained run-plan artifact. Inside the existing
workspace lock and recovered transaction, the host delegates lifecycle/projection
validation to `FlowRunLedgerCoordinator.validateInitialStartAdmission`, attests
the current candidate/action/decision bytes, and commits the first bound plan
atomically. Existing candidate artifacts and action history remain unchanged.
No preparer or executor starts before this winner-only commit. Failed/blocked
resume continues through the distinct resume admission contract below.

The workspace storage owner admits a failed or blocked run under its existing
cross-process workspace lock. After transaction recovery it validates the current
ledger and manifest, delegates the lifecycle comparison to
`FlowRunLedgerCoordinator.validateResumeAdmission`, verifies retained decision
projections and artifact bytes, and decodes the exact canonical plan binding.
The decoded plan must equal both current and proposed projections. The running
proposal is committed with its manifest and decision projections in one existing
workspace transaction. A competing revision, changed status or changed plan fails
before preparation, executor invocation or replaceable output writes. The kernel
owns allowed transitions and proposal construction; the host owns atomicity and
byte attestation. No load/save default substitutes for this admission.

Candidate attestation preserves `FlowStageApprovalValidating`: the wrapper forwards
the original approval, reviewed result and context to the wrapped validator. A
stage without that protocol keeps the generic approval gate.

### Rejected review decision revision

The kernel owns whether a rejected decision may be revised and the legal rejected
stage projection through `FlowRejectedApprovalRevision`. The host's
`reviseRejectedApprovalArtifact` operation holds the existing workspace lock,
recovers pending transactions, and verifies the active rejected approval, its
immutable original reviewed-result bytes, proposed approval/action bytes, exact
ledger revision and unchanged plan. It commits one active replacement with the
new action and immutable old/new history artifacts in one workspace transaction.
Approved decisions cannot be reversed through this operation. A competing
revision, changed review content or altered candidate refuses the revision.
History paths are content-addressed under `approvals/history`; prior rejection
evidence remains readable after approval and same-run resume.

### Exact release facts and lifetime

The host implements the narrow `ReleaseExactFactsReading` port from a run-owned
exact root revision and an authenticated workspace session. Read-only dependency
resolution uses the existing resolver and real snapshots, not an edit request or
the requested bundle's digest. The observation includes the actual canonical graph,
root, role/revision inventory, retained evidence and observation window. All exact
database snapshots remain held through the real authorizer's initial and final
facts reads. Historical retention outcomes are obtained using retained original
requests; current claims are independently read through authenticated database
handles. Foreign scope, missing facts, released claims and generation drift cannot
be replaced by old receipts.

ReleaseEngine owns graph digest reconstruction, desired-to-actual comparison,
independent clock and observation-age policy. Snapshot leases prevent collection;
they do not pin retention claims or create a cross-database transaction. The host
closes every snapshot and its owned session successfully before persisting an
authorized result. Cleanup failure retains the primary and cleanup causes and
blocks publication. Exact reviewed stage-result bytes remain distinct from the
signoff bundle bytes and are passed unchanged to release bundle construction.

### Bounded process control

Durable cancellation I/O belongs to the host. A scoped monitor uses an independent
store and bounded local regular-file reads, nonblocking lock acquisition with a
deadline, and explicit ledger/control byte ceilings. It verifies canonical
ledger/manifest/control projections and digests; pending recovery, contention,
oversized or malformed input becomes an explicit control failure. Operational
defaults are named host policies; callers can supply larger positive finite budgets
without changing domain semantics. The monitor cancels and joins before its scope
ends. The process runner consumes only synchronous `TimedProcessControl` state.
Every process call supplies output and cleanup budgets. Raw output and primary
failure remain retained independently from pending cleanup ownership; a cleanup
handle is completed or explicitly transferred before any diagnostic conversion.
Geometric XOR reserves its cleanup capacity before invoking the release engine.
On process failure it closes the process owner before removing the lower-owned
workspace. A pending close transfers the raw failure and records the retained
workspace path; completed cleanup retains the original stdout/stderr bytes as
flow artifacts. This caller boundary does not qualify the tool or publish a
tapeout.

### Current domain intake

The executable `logic.lower` stage and its legacy metadata-only request/product
are retired. Source-owned callers use the existing Runtime source simulation
request or actual-cell synthesis request with exact source, actual Liberty and
explicit saved limits. Canonical draft RTL snapshots are not converted into
invented source, library or checked receipts. `LogicElaboration` and PowerIntent
continue to own canonical IR workflows. Historical run/artifact inspection is
read-only; obsolete simulation/structural evidence schemas cannot become current
functional or release evidence. The operation catalog and readiness projection
name the artifacts actually emitted by current stages, including
`logic-simulation-result` and its retained, index-bound artifacts.
`LogicSimulation` configuration contains the required `requestInput`, `stageID`
and tool selection. The prior design/stimulus/PDK initializer that could not invoke
the current source Runtime is removed. Schema-8 current request configurations
remain valid; obsolete configurations missing `requestInput` fail decoding rather
than constructing a callable unsupported branch.

Removing legacy engine dependencies requires migrating all active source-owned
fixtures first. Co-located current simulation, checked mapping/STA/replay, DB/CAS,
retention and approval/resume tests remain present. Schema-8 and schema-1 ordinary
SPICE compatibility below preserves valid numerical input values and is unrelated
to retiring obsolete logical execution. Package dependency removal belongs to the
package manifest owner after production and test imports are absent.
The Sky130-named control-plane fixture retains its original empty `top` source,
uses an explicitly identified sample INV Liberty, and supplies saved limits.
Its injected unit executors prove DB/CAS/retention/lineage behavior only. They do
not issue a current native receipt or process qualification. Separate actual-cell
Runtime tests own native mapping, checked replay and STA proof.
The independent EndToEnd geometry smoke fixture supplies its declared AND2
logical/timing netlist through public `TimingCore.TimingDesign` encoding with the
same ports, instance and connections. That profile's physical request consumes
the exact netlist identity and caller-owned initial geometry; it does not decode
the artifact as a canonical LogicIR schema or claim mapped functional handoff.
Its separate typed INV timing fixture keeps the original Liberty law and SDC.
The host RTL descriptor removes the retired mapped-metadata structural view.
Current RTL-to-RTL structural comparison and independent checked Logic Runtime
proof paths retain their respective lower-owned meanings and capabilities.

Actual-cell release and database intake delegates checked receipt, startup, proof
and STA verification to LogicEngineRuntime. Decoded flags never construct proof.
Runtime simulation schema4 separates execution completion from specification
assessment. Release intake requires a root-bound independent acceptance loader,
the complete retained request/source-or-receipt/specification/observation closure,
and an assessed pass for the exact run and release design. Unassessed execution
blocks; assertion violations fail. Runtime replay never grants process
qualification or human approval, which retain their existing independent owners.
Runtime owns the independently replayed operational input closure, including the
mapped netlist and consumed PDK when present. Host evidence must exactly match
that closure; it never adds caller-declared transitive inputs to provenance.
Source simulation without a consumed PDK remains insufficient for release assembly.
Qualification assessment pins independent policy, metric definitions, criteria
and reference sources before results are evaluated. Assessment-only sources are
retained without claiming that domain execution consumed them. Health identity
completeness and metric qualification remain separate contracts.
For RTL primary and oracle gates, the operation's tool registry supplies the
explicit expected `ToolTrustProfile.assessmentPolicyArtifact`. The executor
adds that pin to the lower RTL policy's public requirement and delegates the
decision to `ToolTrustEvaluator`. It does not derive an expected policy from a
qualification record, health result or execution output. An absent expected
pin remains absent and metric evidence is refused.
RTL audit inventories and oracle resume membership use the typed bindings'
logical IDs. Content references retain their digest-derived artifact identities;
those identities are never interpreted as logical filename prefixes. Resume
still requires the verified stored request, result, assessment and audit to
agree before reusing the existing correlated result.

The default DFT executor gives its filesystem artifact store the actual
workspace artifact root ID, matching the flow-backed input readers. Retained
scan implementation references can therefore be replayed by the subsequent
ATPG operation without changing their content identity or availability. The
standalone DFT store's default root is not used for host composition; the
lower store still verifies exact root, path, digest and byte count.

Ordinary and profile SPICE callers preserve explicit diode input policy,
preparation ceilings, selected analysis capabilities and source-resolved temperature
through lowering and native preparation. Cancellation reaches the same native
token. All existing declared analyses retain their numerical owner and failure
contract. Physical request/snapshot schema and source-bound unknown measurements,
and RTL structural evidence kind without functional proof IDs, remain lower-owned.
Persisted ordinary simulation entries encode their explicit simulation policy.
Schema-8 entries created before that field existed migrate only an absent key to
the named `legacyStandard` policy with the previously selected standard input
and temperature defaults. A present null or malformed policy is rejected.
Re-encoding writes every policy field, so subsequent replay carries the chosen
policy explicitly. This compatibility rule does not override an explicit caller
selection or claim numerical/process qualification.
The former ordinary caller used the CoreSpice `f2bd586` untyped diode descriptor,
which admitted depletion (`cjo`), diffusion (`tt`) and breakdown (`bv`). Both the
ordinary constructor default and `legacyStandard` therefore explicitly select
the current public `genericDiodeV1` profile that admits those features under
finite preparation ceilings. An explicit `coreDiodeV1` choice keeps its narrower
lower-owned admission contract. Ambient and nominal defaults remain 27 Celsius;
source temperature declarations retain their existing precedence.

### Host behavioral evidence

Focused tests exercise atomic resume contention and canonical-byte refusal,
wrapped approval validation, authenticated graph/current-claim lookup with held
snapshot cleanup, bounded cancellation and raw process failures, and current
domain intake. The existing actual physical candidate fixture supplies same-base
failure, repair and rejection/approval lineage. A newly isolated built CLI run
executes the same canonical ledger through failure, repair, rejection, approval
and same-run resume. Package fixtures prove decision behavior only; they do not
grant process qualification or authorize publication.

### Numeric repair selection

[Exact change selection](../../SPEC.md#exact-change-selection) applies only
to the database runner. Read the exact base through the executor's existing
bounded snapshot reader, close it and match its source reference. A selection
read or close failure ends the request before candidate publication. During
ranking, use an invocation-local immutable index of exact numeric targets.
An ambiguous target cannot prove equality. Compare integers by exact conversion
and real numbers by equality. Do not infer the stored value from a bound.
Filter the ranked drafts before taking the candidate prefix and assigning
ranks. Apply the iteration prefix to the persisted selection. Empty selection
uses the existing no-candidates error.

The extra read has the same page limit as execution. Scratch space is linear
in the base parameter count and the largest assignment vector. Release the
index after selection. Execution still independently opens the exact revision,
checks the source bytes and applies domain validation. Child identity, operation
ownership, verification, termination and promotion rules remain unchanged.

### Planning input diagnostics

[Planning admission](../../SPEC.md#agent-planning-diagnostics-and-admission)
uses FlowArtifactBinding.path for caller-visible paths. A local path is
project-relative. Service references retain their qualified description.
Map the local referencer's fileNotFound only at explicit input resolution.
Other errors retain their cause. The translator binds the diagnostic report,
the registry supplies executable actions, and the validator checks the
projection. A diagnostic operation's declared maturity supplies no permission
to run it. Verify these boundaries through the PEX translator, CLI, validator,
parameter generator, plan synthesizer and selected action resolver.

### Rejection history selectors

[Feedback selection](../../SPEC.md#rejected-feedback-selection) is owned by
candidate generation. A review suggestion may name a logical binding or its
digest-derived identity. Match both against a single run manifest. Resolve
at most one binding in a single pass and reject ambiguity across snapshots.
Read and verify the selected bytes once using the workspace reader and its
existing page, total-byte, work and duration limits. Parse those same bytes,
check record run IDs and feed the summary into scoring. A path supplied alone
continues to support an external project file. The runtime does not infer
the newest snapshot from lexical path order.

### Terminal rejection snapshots

[Terminal rejection history](../../SPEC.md#terminal-rejection-history) has
two owners. The planning store reconstructs the chain in ledger action order
from the canonical pre-terminal materialization, then follows exact output
references among rejection bindings. It verifies the selected bytes and
rejection IDs. Each attempt owns its decoded values and proposed snapshot.
The workspace store compares the read revision inside the existing exclusive
workspace transaction before publishing any files. Stale reads return the
kernel concurrent-update error for bounded reread and recomputation. Existing
action callers retain their public API and replay semantics. No new persisted
fields, process locks or mutable shared state are required.

### Explicit golden transient controls

The [assessment contract](../../SPEC.md#optional-transient-controls-for-waveform-assessment)
is scoped to the native corpus runner. The caller supplies an immutable value
that binds sampling to all solver limits. The runner owns this value and its
native engine for the duration of the assessment. A separately injected engine
cannot claim the policy. The report retains the selection. CoreSpice owns
grid generation, limits, cancellation and errors. Existing flow factories
and saved requests retain their current configuration and wire format.
This adds no shared mutable state, execution ordering or lifecycle transition.
