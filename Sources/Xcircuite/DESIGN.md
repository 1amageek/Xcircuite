# Xcircuite Module

## Purpose and Scope

Compose exact domain inputs with host flow execution. Parent:
[Xcircuite package](../../DESIGN.md). Child: [TimingSTA](TimingSTA/DESIGN.md).
Child: [PEX](PEX/DESIGN.md). Child: [LayoutCommand](LayoutCommand/DESIGN.md).
Child: [ElectricalStandardLayout](ElectricalStandardLayout/DESIGN.md).
Child: [PhysicalStageImport](PhysicalStageImport/DESIGN.md).
Other existing host composition remains under the parent package contract.

## Responsibilities and Boundaries

Own runtime-spec composition, artifact resolution and domain stage adapters.
Domain engines own algorithms, semantic input admission and raw observations.
DesignFlowKernel owns flow lifecycle, approval and resume.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Exact host input and artifact identity | Host composition | Stage wiring is not process qualification |
| [ToolQualification](../../../ToolQualification/DESIGN.md) | depends on | Declared execution identity in ToolEnvironment | Retained record admission | Declared identity does not independently qualify an image |
| [PEXCore](../../../PEXEngine/Sources/PEXCore/DESIGN.md) | depends on | Typed process-profile capture roles | Qualification input authority | Captured paths and logical IDs do not substitute for semantic roles |
| [PEXPersistence](../../../PEXEngine/Sources/PEXPersistence/DESIGN.md) | depends on | Exact-role record lookup and canonical manifest encoding | Retained evidence comparison | Byte integrity remains checked through the retained artifact reader |
| [ElectricalModel](../../../PEXEngine/Sources/PEXCore/ElectricalModel/DESIGN.md) | depends on | Validated model selection and normalized domain digest | Native qualification catalog membership | The digest is numerical identity, not independent qualification |
| [NativeBackend](../../../PEXEngine/Sources/PEXAdapters/NativeBackend/DESIGN.md) | depends on | Typed topology evidence and measured execution image | Actual native model and law | Host admission does not recompute extraction |
| [TimingSTA](TimingSTA/DESIGN.md) | child | Explicit source/corner mapping | STA request composition | Global corners do not imply library support |
| [PEX](PEX/DESIGN.md) | child | Exact native input capture and PEX stage execution | Native flow composition | Native configuration expected identity is separately bound |
| [LayoutCommand](LayoutCommand/DESIGN.md) | child | Exact producer artifact admission | Native layout flow composition | Logical IDs do not replace producer roles |
| [ElectricalStandardLayout](ElectricalStandardLayout/DESIGN.md) | child | Actual route width and lossless square-cap projection | Electrical preparation | Unknown dimensions cannot be supplied by configuration |
| [PhysicalStageImport](PhysicalStageImport/DESIGN.md) | child | Exact physical import and explicit candidate retention | Canonical candidate composition | Raw observations and qualification remain external |

## Architecture

```text
Runtime spec -> validated domain stage adapter -> exact artifact resolver
    -> domain request / engine -> retained request, result and flow gate
```

## Contracts and Invariants

### Exact PDK manifest handoff

PDK validation, view, rule and oracle adapters resolve a complete flow binding and
call [PDKManifestLoading](../../../PDKKit/Sources/PDKDiscovery/ManifestLoading/DESIGN.md)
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


Native timing release intake distinguishes ordinary analytical completion from
production scope. [TimingEngine cap-load reduction](../../../TimingEngine/Sources/TimingCore/ParasiticReduction/DESIGN.md)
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
loweringConfiguration, deviceRegistry and validated operatingConditions compose
one admission; initial binding, every DC sweep rebind and seeded Monte Carlo
lower/bind use that same resolved policy and conditions. Level54 preparation
budgets are explicit deck intent, never model parameters or host defaults. Parsed
noise intent is carried by those factories before topology preparation. Missing
BSIM4 policy and lower numerical failures propagate as typed errors; failed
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
checks explicit Level54 OP/DC/Monte Carlo composition, typed missing preparation
policy, source temperature and actual output noise. CoreSpice owns model equations
and preparation; these tests prove the host public composition, not foundry
qualification. Changes to those factories require rechecking all host bind paths.

[Managed database providers](../XcircuiteDatabaseProviders/DESIGN.md) own participating local backing leases and qualified container transfer; this module consumes that public contract.

### Sample-process inverter characterization proof

[`PhysicalInverterCharacterizationFixture`](../../Tests/PhysicalInverterCharacterizationTests/DESIGN.md)
in its isolated test module owns a nominal,
nonproduction characterization of the unchanged
[`PhysicalInverterMasterFixture`](../../Tests/PhysicalInverterTestSupport/DESIGN.md)
four-port INV and its W=2 um/L=0.18 um transistors. The explicit Level1 analytical
coefficients come from CoreSpice's C16 CMOS transient fixture; they do not represent
a foundry model. CoreSpice owns the model equations, preparation, transient work
budget and measurement interpolation: see [CoreSpiceAnalysis](../../../CoreSpice/Sources/CoreSpiceAnalysis/DESIGN.md).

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
LVSEngine request-slot IDs defined by [LVSEngine](../../../LVSEngine/DESIGN.md).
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

### Proposed exact PDK profile handoff

Status: proposed successor composition, separate from implemented exact manifest
handoff. [PDK profile admission](../../../PDKKit/Sources/PDKProfileAdmission/DESIGN.md)
owns the selected process source guarantee; engines own executable semantics.
The runtime carries an exact profile definition/claim plus an explicit stage
requirement. It resolves availability, re-admits the profile and binds the stage
projection into its typed request. Consumer intake and actual provenance are
compared using the lower owner's consumption algorithm before a successful gate
is published. `completed` inventory status or a decoded profile claim cannot
substitute for admission. Persist the request, profile claim, actual consumption
claim, budget observations and domain result under the same run/candidate identity.

Native simulation must use CoreSpice's loaded-source graph rather than discarding
include capture evidence after parse. Timing preserves its current strict
corner/library selection. Physical/PEX/DRC/LVS/DFT and other profile-consuming
adapters bind only their explicit required subset and retain actual view/deck/
model/configuration evidence; a backend without consumption coverage remains
blocked for that scope. Numerical capability, qualification, human approval and
release authorization retain their owners. Existing release admission is not
weakened by input-profile success.

Resume reopens the same retained definition/revision and exact references, not
current directory contents or a new latest PDK. Dependency/profile edits invalidate
affected stage evidence and require a new explicit request/candidate; flow policy
owns the re-verification decision. Database integration uses existing locks and
single-database plans. Dedicated PDKIdentityHandoffTests (and planned profile
cases) must be declared in the standard workspace shard inventory. Verify an
actual include change, required optional asset absence, wrong corner/section,
extra source, retained roundtrip and resume refusal through native stages.
