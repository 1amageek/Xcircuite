# Xcircuite

## Storage boundary

`XcircuiteWorkspaceStore` is the concrete filesystem boundary for the
project-local `.xcircuite` directory. Each actor instance is bound to exactly
one normalized project root; protocol calls carrying another root fail with a
typed error. `ArtifactReference` is a location-independent content identity;
`FlowArtifactBinding` carries the exact `ArtifactAvailability` used to resolve
project-relative `.xcircuite/...` paths. DesignFlowKernel remains unaware of the
concrete directory. The store rejects traversal, absolute artifact locations,
workspace symlinks and intermediate symlink escapes. Immutable artifacts and
revisioned run-ledger compare-and-swap updates are serialized by an atomic file lock.
Flow lifecycle and approval semantics remain in `DesignFlowKernel`.
Routine lifecycle reads load validated ledger metadata without forcing a
whole-run artifact scan. Resume, approval authentication, release
authorization, and explicit audit paths use `loadAttestedRunLedger(runID:)`,
which first recovers pending transactions and then verifies canonical
projections, decision projections, and every retained artifact.

`.xcircuite` does not store DesignDatabase revision pages, semantic indexes,
transaction state, WAL records, checkpoints, or recovery metadata. It stores
workspace composition, availability, run evidence, actions, approvals, and
resume metadata. Project-manifest schema version 4 persists a canonical,
secret-free DesignDatabase mount configuration. `XcircuiteWorkspaceRuntime`
resolves an immutable host provider registry, opens required mounts through
`DesignDatabaseRuntime`, preserves optional-mount failures as typed resolution
evidence, and returns an owning `XcircuiteWorkspaceSession`. The first host profile,
`XcircuiteManagedLocalSQLiteContainerProvider`, constructs managed-local SQLite only
through the fixed framework's public `DBContainer.sqlite` API. It keeps framework
security enabled and admits the dedicated DesignDatabaseRuntime storage role; caller
authorization remains the separate typed grant/subject-scope policy checked by
DesignDatabaseRuntime. Partial-open and session-shutdown cleanup failures retain the
exact provider-profile identity and underlying close reason through Runtime errors and
database-bound CLI diagnostics. Exact dependency-graph resolution,
effective-grant evidence, candidate execution, common verification, approval,
reference CAS, release, retention, and generic acceptance lineage are implemented
and behaviorally verified. Production qualification remains a separate external
tool/PDK/oracle gate.

Terminal run evidence is immutable. Human-review and planning work performed
after completion is retained as action-owned artifacts: content is prepared
first, then artifact bytes, the action record, decision projections, the run
manifest revision, and the project manifest are committed in one workspace
transaction. Fixed-name planning outputs and design diffs are redirected to
digest-addressed snapshots with deterministic `planning.captureArtifact`
records. Rejected-plan feedback is retained as cumulative immutable snapshots,
so later planning iterations do not invalidate earlier action digests.

Xcircuite is the headless core runtime of the LSI semiconductor design
platform. It provides the project-aware flow, CLI, artifact ledger integration,
tool qualification, and Agent-operable planning surface used by both
`circuit-studio` and non-UI callers.

`.xcircuite` project runtime is the composition boundary between
`DesignFlowKernel` and the engine packages. Stage executors invoke domain
protocols directly and project their typed results into flow records, gates,
and persisted artifacts. Domain verdict logic and parsers stay in the engine
packages; the explicit PDK external-inspection provider is the controlled
process boundary, using `SignoffToolSupport` and retaining raw process evidence
before `PDKKit` validates the typed result.

`XcircuiteEnginePackageDescriptor` expresses input and output roles with
CircuiteFoundation's open `ArtifactRole` token. Package discovery therefore
shares the same validated semantic role contract as every persisted
`ArtifactReference`; raw strings are not a parallel artifact schema.

## Target DesignDatabase workspace composition

An Xcircuite project is a workspace, not a DesignDatabase. A workspace can
mount multiple independently owned databases and immutable artifact providers.
Every mutating child operation names exactly one writable target database and
one exact base revision. Other mounts are used to open exact read-only dependency
snapshots for that operation.

```mermaid
flowchart LR
  Workspace["Xcircuite workspace"]
  Workspace --> Mounts["Mount catalog and availability"]
  Workspace --> Ledger["Run / action / approval ledger"]
  Workspace --> Target["One writable target database"]
  Workspace --> Dependencies["Exact read-only dependencies"]
  Target --> Candidate["Candidate revision"]
  Dependencies --> Lock["Canonical direct dependency lock"]
  Lock --> Candidate
  Candidate --> Evidence["Diff / receipt / verification evidence"]
  Evidence --> Ledger
```

| Layer | Owns | Does not own |
|---|---|---|
| Xcircuite workspace | mount aliases, provider-profile references, logical availability references, command admission, run ledger | credential material, live sessions, design pages, semantic indexes, revision identity, database recovery |
| Xcircuite host provider | runtime-only credential resolution and destruction, composition from a provider profile to the fixed framework public `Database` facade, and a ready container/session | persisted credentials, canonical identity, DesignDatabase semantics, direct `storage-kit` access |
| DesignDatabase | one independent revision/permission/retention authority, exact dependency lock, candidate commits, named-reference CAS | multi-database orchestration, workspace paths, credentials, release policy |
| Domain package and adapter | domain semantics, canonical facet schema, validation, projection contribution | generic storage, workspace composition |
| ReleaseEngine | immutable multi-database release bundle and release-authorization policy | mutable design state or general candidate approval |

Each `DesignDatabaseRuntimeProvider` owns the framework containers it opens. The
workspace session owns those providers and mounted handles; shutdown closes providers
in reverse profile-open order, and Runtime drains their handles and exact snapshots
before closing each container. Required-mount partial-open failures use the same reverse
cleanup and report failed profile cleanup as typed error data. Page/operation draining,
cleanup persistence in the run ledger execute through retained behavioral evidence.
Production provider qualification remains an external environment gate and does not
weaken the shared lifetime contract.

## DisplayDriver verification architecture

DisplayDriver development composes the existing canonical logic, circuit, layout,
physical, parasitic, timing, and DFT facets instead of adding a monolithic database
facet or Agent facade. Product-specific code owns only specification semantics,
deterministic mixed-signal verification, and immutable Xcircuite registrations.
The verification-only responsibility boundary, model envelope, acceptance corpora,
and implementation sequence are defined in
[`docs/display-driver-architecture.md`](docs/display-driver-architecture.md).

Xcircuite constructs the Runtime registration bundle exactly once from immutable schema
integration contributions; callers cannot inject a completed bundle into
`XcircuiteWorkspaceRuntime`. The bundle contains nine canonical domain contributions and
one compatibility-only OpenDB identity-binding contribution. Compatibility state never
replaces canonical domain state and is not exposed to the planner as a canonical mutation.
The executable mutation registry is built separately from the nine canonical contributions
and currently projects eleven concrete single-facet mutation handlers. An immutable
schema-and-facet compiler-factory registry selects the real domain compiler without a
hard-coded facet switch in the canonical builder; the three Logic facets now use the
object-aware Logic compiler v3, while facets whose object mapping has not migrated remain
on the bounded canonical paged-import compiler.
A database-bound candidate plan carries one exact mutation-input `FlowArtifactBinding`
and an explicit payload budget. The canonical paged-import compiler reads that artifact
through an injected bounded reader and verifies its content identity. The candidate
executor opens and validates the exact base snapshot once, lends it to the selected
mutation compiler or stage-import planner for the duration of compilation, and closes it
on both success and failure. Compilers may query that exact snapshot but cannot select a
different revision, retain it beyond the call, or own its close. This permits domain-aware
compilers such as Logic to preserve stable object identities in one single-facet
`DesignMutationPlan`. Domain adapters remain responsible for decoding, exact-before-state
revalidation, and semantic validation before atomic candidate publication. The executor
returns the complete mutation plan together with the commit execution instead of
discarding the plan after submission. Before accepting either the initial submit result
or a reconciled status result, it rebinds the outcome to the handle's exact database and
authorization-subject scope, the submitted operation and request digest, and the plan's
base revision, schema, dependency root, and semantic graph. A foreign receipt or unknown
outcome fails typed and is never persisted. `XcircuiteCandidateMutationExecutionStore`
independently validates the detached plan/receipt linkage, including the schema digest,
then requires a committed result to carry the bounded `DesignRevisionDiff` returned by
`DesignDatabaseHandle` for the exact base/candidate pair. It persists the mutation plan,
commit execution, and revision diff as separate immutable artifacts for verification,
human review, and lineage assembly. Rejected or unresolved outcomes cannot publish a
revision diff. If diff retrieval fails after a successful commit, the typed error retains
the exact committed operation, request digest, and candidate revision so callers do not
misclassify the durable commit outcome.

Stage-then-import execution accepts only a non-decodable
`XcircuiteVerifiedImportStageResult` capability issued by the workspace resolver.
Its retained evidence pairs the unique succeeded result binding from one exact,
terminal source run with its decoded value and source-run identity. The resolver
verifies terminality, result identity, exact local result location, content bytes,
aggregate edit budget, and every referenced artifact against that source run. The
execution store replays those checks and persists a candidate-local typed bridge
artifact as the candidate action input. Agent-loop lineage schema version 7 retains
the bridge, source run, exact stage result, and referenced artifacts. The lineage
auditor re-opens the immutable source manifest, recomputes the location-independent
source-evidence digest, and requires all exact content identities in release
retention. Regular mutation lineages reject import-stage evidence.

Database-bound candidate verification is dispatched only through
`XcircuiteFlowRunning`, which `XcircuiteFlowRuntime` implements. The dispatcher
re-reads the persisted commit execution, requires a committed candidate, matches
typed verification requirements to the same immutable operation registry, and
requires exact candidate/graph-bound stage inputs. Each retained stage result must
carry a content-addressed `FlowCandidateStageAttestation`; the extractor checks its
run, candidate revision, semantic graph, commit receipt, exact input sequence, canonical-result
logical ID, output set, status, and evidence type before building
`FlowCandidateEvidenceBinding`. `XcircuiteVerificationEvidenceStore` validates the
commit-execution reference and retains that binding as a separate immutable artifact;
it does not own or duplicate `FlowRunResult` lifecycle.

The database-backed numeric-repair fixture now covers both common-verification outcomes:
one candidate uses an independently persisted matching layout netlist and requires exact
CoreSpice/LVS evidence binding, while another uses an independently persisted mismatched
layout netlist and requires a typed failed-flow rejection artifact. These fixture bodies
execute behaviorally together with the missing-parameter terminalization path. The
accepted path publishes an exact candidate while leaving `main` unchanged; the rejected
path retains a typed common-verification failure.

```mermaid
flowchart LR
  Commit["Candidate commit receipt"] --> Dispatch["FlowRuntime verification dispatcher"]
  Dispatch --> Context["Exact candidate context artifact"]
  Context --> Consume["Executor input-consumption check"]
  Consume --> Attestation["Typed stage attestations"]
  Attestation --> Evidence["Exact candidate evidence binding"]
  Evidence --> Policy["DesignFlowKernel decision / authorization"]
  Policy --> CAS["Xcircuite grant check and reference CAS"]
  CAS --> Ledger["Promotion ledger record"]
```

The common dispatcher and generic attestation extractor are implemented.
`FlowRunPlan` persists generic per-stage input bindings, and Xcircuite decorates runtime
executors to emit an attestation only after a stage-specific input-consumption receipt
matches the exact context and the current typed execution-attempt ID. Candidate
verification-context schema version 2 distinguishes an already materialized exact
artifact identity from a prior-stage output selector. A selector must name a concrete
artifact logical ID and a preceding stage; the runtime resolves it only from a retained,
succeeded stage result, verifies the selected content, and records the resulting exact
identity in the consumption receipt and attestation. The dispatcher independently
replays the same selection against the completed run before accepting the evidence.
DRC, LVS, PEX,
and CoreSpice simulation now validate their
resolved engine inputs through this contract. The remaining production executors and
installed-tool qualification still keep production readiness blocked; no legacy direct
verification path is used as a fallback. The required behavioral corpus fixtures route
every verification family through this same runtime and attestation boundary.
DesignFlowKernel
issues policy authorization only;
`XcircuiteCandidatePromotionExecutor` remains the owner of provider-grant validation,
reference CAS, outcome reconciliation, and ledger persistence. It requires both
`promoteReference` and caller-owned outcome-inspection authority before issuing the CAS,
validates every returned operation/request binding, reconciles unknown outcomes without
reissuing the mutation, and persists the initial plus final status as one immutable
promotion record through the workspace store. DesignFlowKernel decisions and
authorizations bind the retained exact design-diff identity and are retained separately by
`XcircuiteCandidatePromotionPolicyArtifactStore`, while validated
`ReleaseExactBundle` values produced by
`DefaultReleaseExactBundleBuilder` are retained without changing ReleaseEngine
inventory or policy by `XcircuiteReleaseExactBundleStore`.
`DefaultXcircuiteAgentLoopLineageAssembler`
resolves the concrete operation registration and joins these owner-issued values and
bindings into one validator-checked, content-addressed lineage artifact; it does not
execute mutations, verification, policy, CAS, or release authorization.
`XcircuiteAgentLoopLineageStore` verifies every referenced artifact before publication.
References not already retained by the target run are copied into an immutable
run-local availability as inputs of an explicit capture action; the lineage artifact is
then retained as the output of a separate lineage action. This preserves content identity
while keeping produced outputs and captured external inputs as distinct ownership roles.

Hosts update the persisted mount catalog through
`upsertDatabaseMount(_:)`, `removeDatabaseMount(_:)`, or
`replaceDatabaseMounts(_:)`. Each operation re-reads and validates the current
manifest while holding the cross-process workspace lock, changes only the mount
field, and atomically replaces the manifest. There is no public whole-manifest
save operation that can overwrite independently committed run, artifact, or
identity updates.

Mount aliases are local conveniences and never enter canonical design state.
The candidate manifest stores the exact direct dependency set by database and
revision or by location-independent artifact content identity. `latest`,
workspace paths, credentials, and mutable mount names are prohibited as
canonical dependency selectors. There is no cross-database transaction or
distributed named-reference CAS.

Xcircuite emits two different graph artifacts. The semantic dependency graph contains
only exact targets, roles, schema/feature constraints, interface digests, and immutable
retention-contract identities; its digest is stable across provider/location changes.
Separate resolution evidence records mounts, providers, effective authorization grants,
opaque non-secret authorization subject-scope IDs, exact revisions consumed per mount,
bounded artifact access/close receipts, interface-verifier receipts,
retention-authority receipts, budgets, and provenance. Resolution-evidence schema version
4 derives aggregate artifact byte, page, work-unit, and elapsed-time accounting from the
retained access receipts and rejects accounting that exceeds the one-resolution budget.
The workspace resolver traverses
exact direct locks recursively, rejects cycles, missing mounts, schema/capability
mismatches, budget overruns, lock-root tamper, and stored semantic-digest mismatch. Domain
interface semantics and retention authority remain injected protocols; the resolver
records their exact receipts but does not own either policy. Resolution evidence is
auditable input evidence but never revision or release semantic identity.

Database operations are identified by database + stable authenticated subject scope +
local operation ID. Xcircuite records the complete returned reference. A mutation request
cannot choose a scope, same local IDs across scopes do not collide or disclose, and
caller-owned commit/reference/retention status requires the exact scope plus
outcome-inspection authority.

One database is the correct unit when logical, physical, parasitic, timing, DFT,
photonic, optical-mode/material, or release-coupled multi-physics facets must
preserve one atomic design invariant and release lifecycle.
Separate databases are used when ownership, permissions, release cadence, or
retention authority are independent, such as a PDK, reusable IP, standard-cell
library, child block, package assembly, or top-level integration design.

Retention policy remains in Xcircuite/ReleaseEngine, while DesignDatabase executes
operation-identified retain and exact revision+claim-generation release transitions.
Claim IDs are never reused, unknown outcomes are reconciled before policy advances, and
release does not directly delete a revision.

Numeric loops and late ECO workflows may orchestrate several databases, but
each mutating iteration is a separately receipted single-database child
operation. A parent update that consumes a changed child must explicitly repin
the child's new exact revision before producing another candidate.

## License

Xcircuite is source-available under the
[Xcircuite Commercial License 1.0](LICENSE). The public repository grants
Evaluation Use only. Production use, commercial product integration,
customer-facing deployment, redistribution, and sublicensing require a
separate written Commercial License Agreement with 1amageek.

See [the licensing model](docs/licensing.md) for the rights matrix and the
distinction between Xcircuite code and Third-Party Components.

## Umbrella architecture

[`Xcircuite`](https://github.com/1amageek/Xcircuite) is the umbrella runtime for
the local-first semiconductor design platform. The packages below remain
independently usable and own their domain contracts; Xcircuite composes them
through typed stage executors, artifact references, trust gates, and the
`.xcircuite` run ledger.

| Package | Responsibility | Repository |
|---|---|---|
| `CoreSpice` | In-process SPICE simulation and waveform analysis | [CoreSpice](https://github.com/1amageek/CoreSpice) |
| `semiconductor-layout` | Layout IR, editing, placement/routing, and native DRC preparation | [semiconductor-layout](https://github.com/1amageek/semiconductor-layout) |
| `swift-mask-data` | GDSII/OASIS/LEF/DEF/CIF/DXF mask-data I/O | [swift-mask-data](https://github.com/1amageek/swift-mask-data) |
| `DRCEngine` | Native and external DRC execution, diagnostics, and artifacts | [DRCEngine](https://github.com/1amageek/DRCEngine) |
| `LVSEngine` | Native and external LVS execution, matching, and assessment | [LVSEngine](https://github.com/1amageek/LVSEngine) |
| `PEXEngine` | Parasitic extraction, canonical `ParasiticIR`, and PEX artifacts | [PEXEngine](https://github.com/1amageek/PEXEngine) |
| `ToolQualification` | Tool capability, health, evidence, and trust gates | [ToolQualification](https://github.com/1amageek/ToolQualification) |
| `DesignFlowKernel` | Stage lifecycle, retries, approvals, and resume | [DesignFlowKernel](https://github.com/1amageek/DesignFlowKernel) |
| `SignoffToolSupport` | PDK discovery and safe external-process execution | [SignoffToolSupport](https://github.com/1amageek/SignoffToolSupport) |

## Development

Xcircuite is distributed as a Swift Package Manager library and exposes the
`Xcircuite` library together with the `xcircuite-flow` command-line tool. Use
the package manifest as the source of truth for dependency resolution. Build
with `swift build`; run Swift package tests through the timeout-bounded
`Xcircuite-Package` Xcode scheme. The package does not require a UI session or
a project-specific checkout layout. Xcircuite is publicly available at
<https://github.com/1amageek/Xcircuite>.

## Stage executors

| Type | Responsibility |
|---|---|
| `LogicElaborationFlowStageExecutor` / `PowerIntentFlowStageExecutor` / `LogicLoweringFlowStageExecutor` / `LogicSimulationFlowStageExecutor` | Execute the native logic pipeline from source and UPF/CPF through canonical snapshot and lowered execution design; direct input mode consumes the preceding stage's digest-bound artifact without generating mutable handoff requests |
| `PhysicalDesignFlowStageExecutor` | Executes a typed physical-design request for an explicitly allowed stage and retains the engine's immutable artifacts and diagnostics without promoting geometry-smoke execution to production P&R |
| `LayoutCommandFlowStageExecutor` | Applies replayable `LayoutCommands` requests through LayoutCommands' public `LayoutCommandRunning` protocol, verifies every runner-declared artifact against its bytes, digest, byte count, and evidence producer, safely normalizes locators to workspace-relative paths without dropping producer lineage, and can emit DRC-compatible JSON plus standard layout exports for downstream DRC/LVS/PEX stages |
| `DRCFlowStageExecutor` | Resolves and verifies exact DRC inputs, persists an immutable typed request and retry-replaceable producer-bound canonical execution result, indexes `drc-summary`, emits violation evaluation channels, and verifies manifest producer plus output integrity before stage success |
| `LVSFlowStageExecutor` | Resolves and verifies exact LVS inputs, persists an immutable typed request and retry-replaceable producer-bound canonical execution result, indexes `lvs-summary`, and verifies manifest producer plus output integrity before stage success |
| `PEXFlowStageExecutor` | Runs PEX through `PEXEngine`, exposes an explicit production factory for the real Magic backend, indexes extraction artifacts and `pex-summary` as `ArtifactReference`s, and blocks unavailable infrastructure without fabricating signoff output |
| `DFTFlowStageExecutor` / `DFTOracleCorrelationFlowStageExecutor` | Runs typed DFT requests and correlates retained oracle cases into raw, request-bound observations |
| `ProcessQualificationEvidenceBuilderFlowStageExecutor` | Builds ToolQualification-owned process evidence from independently retained artifact groups |
| `SimulationFlowStageExecutor` | Runs SPICE simulation through the canonical `CoreSpiceSimulationResult` contract, binds its provenance to the persisted netlist input, retains the exact producer on waveform/measurement/result artifacts, emits a run-level evaluation envelope, and gates on measurement expectations plus artifact integrity |
| `PostLayoutComparisonFlowStageExecutor` | Resolves exact pre/post waveform artifact references, retains them in comparison provenance, and persists the retry-safe canonical report with the comparison producer identity |
| `TimingSTAFlowStageExecutor` / `TimingSIFlowStageExecutor` | Invoke TimingEngine protocols directly and resolve every design, library, constraint, PDK, and parasitic input through the injected flow infrastructure before analysis |
| `PDKDiscoveryFlowStageExecutor` / `PDKValidationFlowStageExecutor` | Discover and validate manifest-bound PDKs, forward production-required asset identity and locked-corner policy to PDKKit, then persist the typed result through the workspace transaction boundary with the domain execution producer retained in the artifact, ledger, and run manifest |
| `PDKCorpusValidationFlowStageExecutor` / `PDKOracleFlowStageExecutor` | Execute retained-corpus and oracle comparison contracts, preserve blocked/failed semantics, and retain result provenance as retry-safe run evidence |
| `PDKStandardViewInspectionFlowStageExecutor` / `PDKRuleDeckInspectionFlowStageExecutor` | Inspect manifest-bound standard views and rule decks locally or through the typed external process provider, persist retry-safe result evidence with its measured producer identity, and preserve blocked/failed contract diagnostics |
| Electrical corpus stage | Persists raw corpus and independent-oracle observations for ToolQualification without issuing trust |
| `PhysicalDesignReviewFlowStageExecutor` | Persists an immutable physical-design review packet, records the generic approval gate, and delegates reviewed-artifact integrity validation to `PhysicalDesignArtifactReviewValidator` |
| `ReleaseAuthorizationFlowStageExecutor` | Composes ReleaseEngine with the project-bound workspace store for verified artifact reads and attested canonical-ledger approval authentication; ReleaseEngine itself remains storage-layout independent |

PDK external inspection is selected by adding `externalProcess` to a tagged
`pdkStandardView` or `pdkRuleDeck` runtime executor. The configuration is
validated before runtime construction, expands only the documented request,
result, project, run and asset placeholders, executes the measured canonical
executable path, redacts configured sensitive argument positions from retained
records and provenance, and writes
`.xcircuite/runs/<run-id>/stages/<stage-id>/raw/external-pdk/` artifacts for the
request, result, stdout, stderr and execution record. The process result is
still subject to `PDKKit` schema, run, asset, format, source-reference and
digest-bound validation; process completion alone never promotes tool trust or
process qualification.

DFT execution and oracle correlation use distinct `dftExecution` and
`dftOracleCorrelation` runtime cases. The DFT stages produce raw results and
correlation observations. Completed scan/BIST mutations are accepted only after
DFTEngine's semantic verifier reopens the source and transformed canonical
artifacts and validates the retained structure; ATPG additionally replays every
detected pattern with the native gate-level verifier. Release evidence assembly
uses that same verifier instead of duplicating DFT semantics. Completed
electrical results must retain canonical exact expected/analyzed entity coverage;
blocked and failed results remain reviewable but cannot become passing release
evidence. A separate
`processQualificationEvidenceBuild` stage uses ToolQualification to build
process evidence; none of these stages issues release eligibility.
`ReleaseEngine` consumes validated signoff evidence and `DesignFlowKernel` owns
approval, waiver, review, and resume.

```mermaid
flowchart LR
  Command["LayoutCommandRequest"] --> LayoutStage["LayoutCommandFlowStageExecutor"]
  LayoutStage --> Document["layout-document.json"]
  LayoutStage --> DRCInput["drc-layout.json"]
  LayoutStage --> MaskInput["standard mask artifact\nGDS/OASIS/CIF/DXF"]
  DRCInput --> DRCStage["DRCFlowStageExecutor"]
  MaskInput --> LVSStage["LVSFlowStageExecutor"]
  MaskInput --> PEXStage["PEXFlowStageExecutor"]
  DRCStage --> DRCReport["DRC report / gate"]
  DRCStage --> DRCSummary["drc-summary.json"]
  LVSStage --> LVSReport["LVS report / gate"]
  LVSStage --> LVSSummary["lvs-summary.json"]
  PEXStage --> PEXReport["SPEF / ParasiticIR / gate"]
  PEXStage --> PEXSummary["pex-summary.json"]
```

`drc-layout.json` is produced only when the runtime spec includes
`LayoutCommandDRCExportSpec`. The adapter keeps this as a flow concern:
`LayoutCommands` mutates layout documents, while `DRCEngine` evaluates rules.
When `drcExport.viaDefinitions` is provided, layout-command vias are expanded
into DRC cut-layer rectangles with preserved net IDs.
Downstream DRC stages should consume this file through
`XcircuiteFlowInputReference.stageArtifact` with artifact ID `drc-layout`, so
runtime configs do not bake in a specific run ID and the recorded artifact digest
is verified before DRC runs.

Standard layout exports are produced when the runtime spec includes
`LayoutCommandStandardLayoutExportSpec`. The export uses `LayoutIO` and
`LayoutTechDatabase` to write GDSII/OASIS/CIF/DXF artifacts with stable artifact
IDs such as `layout-gds`, `layout-oasis`, `layout-cif`, or `layout-dxf`.
Downstream LVS stages consume GDSII/OASIS/CIF/DXF artifacts through
`XcircuiteFlowInputReference.stageArtifact`; PEX stages consume the currently
supported GDSII/OASIS handoff the same way. PEX source netlists and technology
JSON can also be provided through typed input references, which keeps run-scoped
artifact handoff separate from engine-specific extraction logic.

Native standard-layout LVS is profile-driven. Its process-owned extraction
profile, source deck, and process profile ID are explicit runtime inputs; the
profile schema, semantic coverage, identity, and deck digest are verified before
geometry extraction. They can be declared per stage or supplied together by the
run-level toolchain profile.

Runtime configs can also declare an `XcircuiteFlowToolchainProfile` at the top
level. The profile records PDK/catalog provenance, default DRC/LVS/PEX technology
inputs, and the native LVS extraction artifact set for signoff stages. Stage-local
fields override the profile, but stages that omit them can share the same run-level
profile instead of duplicating paths across every executor.

Every successful PEX stage writes `pex-summary.json` with stable artifact ID
`pex-summary`. The file is a `PEXRunSummaryReport` generated from the PEX manifest
and ParasiticIR artifacts, so Agent / CI / Human review can inspect per-corner
top parasitic nets from the `.xcircuite` run ledger without re-running PEX or
scraping logs.

`PEXFlowStageExecutor.production(...)` selects `DefaultPEXEngine.withDefaults()`
and the real backend named by `PEXBackendSelection`. Magic and OpenRCX retain
the measured executable version and SHA-256 identity in canonical provenance;
the stage rejects a producer that differs from its `pex-<backend>` tool ID or
from an explicitly configured expected producer. An unavailable executable,
PDK, or extraction deck is retained as typed `adapterUnavailable`
failure evidence and maps to a blocked flow stage; it does not produce a
`pex-summary` signoff artifact. Test-scoped extractors are injected directly
into `PEXFlowStageExecutor` from the test target and are not part of the public
runtime specification.

PEX stages also write a producer-bound `pex-summary` evidence envelope. The envelope expands
`PEXRunSummaryReport` into Agent-readable observation channels for artifact
completeness, failed corner count, total net/element count, total ground and
coupling capacitance, total resistance, per-corner ParasiticIR/SPEF presence,
and per-corner top-net parasitic values. Completeness gaps route to
`structureMapping`; dominant top-net signals stay at `localSurface` so an Agent
can decide whether the next step is extraction repair or post-layout metric
comparison.

Every DRC and LVS stage also writes a compact review artifact. `drc-summary.json`
uses stable artifact ID `drc-summary` and stores a `DRCRunSummaryReport`.
`lvs-summary.json` uses stable artifact ID `lvs-summary` and stores an
`LVSRunSummaryReport`. These summaries expose status, active/waived error counts,
waiver leftovers, and grouped violation/mismatch buckets while the full engine
report remains the detailed diagnostic source.

DRC stages also write `evidence/drc-summary-envelope.json`. The envelope expands
`DRCRunSummaryReport` into Agent-readable observation channels such as
`drc-active-violation-count`, `drc-violation-bucket-count`, per-rule
`drc-rule-<index>-<rule>-active-count`, related shape/net counts, and suggested
fix channels. Failed DRC buckets route feedback to `localSurface` with repair
planning actions, while missing tool evidence and unqualified calibration remain
explicit observation states instead of hidden log text.
Qualified calibration additionally requires a current retained process
qualification whose implementation identifier, tool version, and binary digest
exactly match the execution producer identifier, version, and measured build.

LVS stages similarly write `evidence/lvs-summary-envelope.json`. The envelope
expands `LVSRunSummaryReport` into `lvs-active-mismatch-count`,
`lvs-mismatch-bucket-count`, per-bucket
`lvs-mismatch-<index>-<rule>-active-count`, layout/schematic count, port, model,
parameter, device-policy, and suggested-fix channels. Feedback routes local
netlist/layout mismatches to `localSurface`, while policy/equivalence mismatches
route to `structureMapping` so Agent repair planning can choose the right edit
surface.

Before DRC/LVS/PEX stage results are persisted, Xcircuite verifies every indexed
stage output artifact with `LocalArtifactVerifier`. The stage result
contains an `artifact-integrity` gate for project containment, symlink
containment, SHA-256, and byte count. DRC and LVS stages also contain
`drc-artifacts` / `lvs-artifacts` gates that decode the engine artifact manifest
and prove every declared output is indexed in `FlowStageResult.artifacts`. PEX
keeps `pex-artifacts` for domain completeness and adds `pex-flow-artifacts` for
flow-ledger coverage of the persisted PEX manifest. A DRC/LVS/PEX engine result
can only make the stage succeed when its domain gate and artifact gates pass.
This keeps run-ledger artifacts, Human review bundles, and downstream
`stageArtifact` inputs on the same manifest and integrity contract.

## Flow runtime

`XcircuiteFlowRuntimeSpec` is the machine-readable runtime configuration used by
Agent / CLI / CI callers. It declares the stage executors that may be used for a
run, the in-process tool descriptors, health status, and trust evidence. The
runtime spec is consumed by `xcircuite-flow run` and `xcircuite-flow resume-run`;
it does not introduce an Agent wrapper.

The versioned JSON contract is documented in
[`docs/flow-runtime-schema.md`](docs/flow-runtime-schema.md).

```mermaid
flowchart LR
  RunSpec["XcircuiteFlowRunSpec\nstages + requiredTool"] --> CLI["xcircuite-flow"]
  RuntimeSpec["XcircuiteFlowRuntimeSpec\nexecutors + qualification record references + toolchainProfile"] --> CLI
  CLI --> Runtime["XcircuiteFlowRuntime"]
  Runtime --> Flow["DesignFlowKernel"]
  Flow --> Toolchain[".xcircuite/runs/<run-id>/toolchain.json"]
  Runtime --> Profile[".xcircuite/runs/<run-id>/toolchain-profile.json"]
  RuntimeSpec --> Catalog["Technology catalog JSON\noptional readiness gate"]
```

| Type | Responsibility |
|---|---|
| `XcircuiteFlowRunSpec` | Run ID, intent, stage definitions, and `ToolTrustRequirement`s |
| `XcircuiteFlowRuntimeSpec` | Executor configuration, optional `ToolQualificationRecord` artifact references, and optional run-level signoff profile |
| `XcircuiteFlowToolchainProfile` | PDK/catalog provenance and default DRC/LVS/PEX technology inputs for shared signoff runs |
| `XcircuiteFlowTechnologyCatalog` | Catalog-backed readiness contract for matching profile PDK/catalog IDs and required local technology files |
| `XcircuiteFlowTechnologyCatalogInventory` | Agent-facing inventory report for PDK-root discovery, catalog entries, required-file resolution, and missing PDK/catalog assets |
| `XcircuiteFlowToolSpec` | Optional digest-bound `ArtifactReference` to a `ToolQualificationRecord` issued outside the Engine |
| `XcircuiteFlowRuntime` | Runs through `DesignFlowKernel`; resume first loads an artifact-attested ledger and stops before execution if any retained artifact is missing or changed |

`xcircuite-flow validate --project-root <path> --runtime-config <path>` gates
catalog-backed profile readiness before execution: profile IDs, PDK/catalog
matching, profile allow-lists, safe paths, and required file existence.
`xcircuite-flow inspect-toolchain-profile --runtime-config <path>
[--project-root <path>]` returns the same readiness state as JSON without
throwing on failed readiness, so Agent / CI callers can inspect missing
PDK/catalog files and decide the next action.
`xcircuite-flow inspect-technology-catalog --catalog-path <path>
[--project-root <path>]` lists catalog entries and required-file status directly.
It can also read `toolchainProfile.technologyCatalogPath` from
`--runtime-config`, and `--pdk-root <path>` performs bounded catalog discovery
under a local PDK root. Relative required files resolve from the catalog
directory first, then from declared PDK roots, so Agent callers can compare a
runtime profile against the broader local PDK inventory before selecting a
signoff profile.

The physical-design review boundary is intentionally narrower than signoff. It
proves immutable-manifest review, human approval binding, artifact re-hashing,
and same-run resume; it does not claim DRC, LVS, PEX, timing, foundry, or
process qualification. The retained Xcircuite regression covers this boundary
through `PhysicalDesignFlowStageExecutorTests/physicalReviewApprovalResumesFlow`.

The retained `EndToEndDesignFlowTests/retainedMultiEngineRunResumesAfterReview`
test additionally executes one run through SystemVerilog elaboration, lowering,
logic simulation, timing STA, physical floorplanning, layout materialization,
native DRC/LVS, a PEX stage, review-packet integrity, human approval and same-run
resume. Logic lowering consumes the elaboration artifact, logic simulation
consumes the lowered artifact, and DRC consumes the materialized layout artifact;
the test asserts the producer digests in downstream provenance/manifests. This is
integration evidence for the current handoff path; the test-scoped PEX
implementation proves the stage contract rather than physical signoff, and the
run does not promote local results to external-oracle or foundry/process
qualification.

Platform readiness covers LogicDesign, LogicEngine, RTL verification, DFT,
physical design, STA/SI, electrical signoff, release, and tapeout in addition to
the simulation/layout/DRC/LVS/PEX domains. Operation declarations alone never
pass a milestone: retained xcodebuild execution records, artifact integrity,
execution provenance, and stage gates are required. The
`production-qualified-release-flow` evidence remains mandatory and is not
provided by fixture or blocked-stage tests, so local smoke execution cannot be
reported as production-ready.

Operation readiness is derived from the executable registry and verified retained
evidence. Callers cannot promote an operation by supplying operation-key sets.
`XcircuiteOperationReadinessEvidenceVerifier` re-reads the behavioral execution
artifact and every supporting artifact, verifies byte count and content digest,
and binds the result to the exact handler identity and version before the immutable
registry can project `behaviorallyVerified`. `productionQualified` additionally
requires a replayed canonical `ToolQualificationRecord` whose capability matches
the operation and whose process qualification is current and production eligible.

```mermaid
flowchart LR
  Registration["Concrete registration\nhandler + version"] --> Behavioral["Behavior execution artifact"]
  Behavioral --> Integrity["Bounded byte and digest verification"]
  Integrity --> Registry["Immutable operation registry"]
  Qualification["ToolQualification record\nPDK + independent oracle"] --> Registry
  Registry --> Projection["declared / registered / behaviorallyVerified / productionQualified / blocked"]
```

Agent-loop lineage schema version 7 retains the exact base-to-candidate
`DesignRevisionDiff` alongside the mutation plan and commit receipt, separates
qualification records from their supporting corpus, health, identity, and oracle
artifacts, and retains exact dependency content plus interface/retention verification
artifacts. A stage-then-import lineage additionally retains a candidate-local bridge
to one exact terminal source run, its succeeded stage result, and every referenced
artifact, while a regular mutation rejects that edge. The lineage auditor reconstructs
and re-hashes the direct dependency lock and transitive semantic graph, matches every
edge to resolution evidence,
re-reads the typed diff artifact, requires its revision pair to match the committed
candidate, requires release content to retain it, replays ToolQualification validation,
and decodes and checks human approvals against
the exact candidate evidence and exact retained diff binding, verifies the
decision-bound diff content identity, and reports whether the verified lineage is only
behavioral or is production qualified. Arbitrary JSON, a test identifier, or an
artifact inventory cannot establish either state.

The `agent-operable-design-loop` readiness milestone additionally requires one
unambiguous audited lineage for each canonical acceptance corpus. The
`sky130A-open-reference-v1` lineage must retain successful Logic synthesis,
CoreSpice simulation, layout command, native DRC, LVS, PEX, STA, and electrical-signoff
stage evidence. The `sky130A-open-reference-dft-v1` lineage must retain successful
RTL lint, Logic synthesis and equivalence, DFT oracle correlation, physical review,
and STA evidence. Release authorization, exact reference CAS, release content, and
retention remain mandatory lineage edges rather than synthetic stage IDs. A missing
corpus, more than one accepted lineage for one corpus identity, or incomplete stage
coverage is a typed readiness error. The acceptance suite now constructs both independent
database-bound lineages. The DFT corpus seeds coherent PDK, standard-cell-library, RTL,
and gate facets, imports a terminal scan-insertion result through the production DFT
import planner into `dft.design`, verifies the candidate, records human approval, performs
provider-authorized CAS, retains the revision, builds the exact release bundle, and
re-opens the complete lineage. Both corpus fixtures use the security-enabled managed-local
provider and reject any public authorizer callback that inherits the Runtime's internal
storage-administrator role. Deterministic corpus executors can establish only
`behaviorallyVerified`; installed tools, a real PDK, and independent oracle evidence are
still required for `productionQualified`. The combined fixture's bounded behavioral test
executes both corpus lineages in this worktree through planning,
registered candidate mutation, common verification, approval, provider-authorized CAS,
exact release/retention, persisted-lineage reload, and readiness assessment. Both audited
corpus identities clear the behavioral readiness diagnostics; this does not qualify the
installed production toolchain.

Canonical circuit and layout mutations now expose cross-facet coherence through the
same immutable registry used by the planner and dispatcher. A circuit mutation requires
CoreSpice plus LVS evidence, and a layout mutation requires DRC plus LVS evidence. LVS
is not reimplemented by the candidate executor: the existing FlowRuntime stage consumes
the exact declared inputs and emits the candidate-bound attestation used by the common
verification dispatcher.

Canonical RTL mutations similarly require both RTL lint and Logic synthesis. The
synthesis executor resolves the request and every design, library, constraint, PDK, and
optional power-intent prerequisite back to one exact retained availability binding,
verifies each binding, and records that complete consumed-input sequence before the
runtime decorator can emit candidate evidence. Equivalence remains a separate
candidate-bound operation, but it can now attest its exact generated request, mapped
design, and synthesis-provenance inputs through retained prior-stage selectors without
inventing future artifact identities during planning.

Engines emit raw `ObservationRecord` values. Domain-specific assessors derive
typed assessments from those observations. `ToolQualification` independently
verifies the retained observations and assessments before issuing a canonical
`ToolQualificationRecord`. Xcircuite receives only a digest-bound
`ArtifactReference` to that record. A run stage can require
the record's qualified evidence through
`ToolTrustRequirement.requiredQualifiedEvidenceKinds`. During runtime
construction, `ToolQualification` re-hashes the record and its retained evidence,
then verifies tool identity, issuer, timestamp, scope, and issuance decisions.
Missing, stale, non-canonical, or mismatched records block at the `tool-trust`
gate and are persisted in `toolchain.json`.
Runtime configs are validated before runtime construction and evidence
attachment: the executor list must be non-empty, executor `stageID`s must be valid
Xcircuite identifiers, duplicate executor stage IDs are rejected, and present
toolchain profiles must pass readiness validation for stable profile / PDK /
catalog identifiers plus safe technology references. Use
`inspect-toolchain-profile` when a structured readiness report is needed without
turning failed readiness into a CLI failure.
Run specs are validated before request construction: intent and stages must be
non-empty, `runID` and stage IDs must be valid Xcircuite identifiers, stage
display names must be non-empty, and duplicate run stage IDs are rejected. When
`xcircuite-flow validate` receives both a run spec and runtime config, it also
checks that every run stage has a runtime executor.

Run specs also carry `FlowStageRetryPolicy` per stage. `DesignFlowKernel`
executes the bounded retry loop, while Xcircuite keeps engine diagnostics stable
enough for policy matching. Transient DRC, LVS, PEX, and simulation backend
failures are normalized to `DRC_EXECUTION_ERROR`, `LVS_EXECUTION_ERROR`,
`PEX_EXECUTION_ERROR`, and `SIMULATION_EXECUTION_ERROR`, can be retried by
policy, and produce `stages/<stage-id>/attempts.json` plus a `stage-attempts`
review-bundle artifact.
`XcircuiteFlowRuntimeTests/runtimeRetriesTransientDRCExecutorFailureAndPersistsAttempts`,
`SignoffFlowStageExecutorTests/lvsExecutorRetriesTransientFailureAndPersistsAttempts`,
`PEXFlowStageExecutorTests/pexExecutorRetriesTransientFailureAndPersistsAttempts`,
and `SimulationFlowStageExecutorTests/simulationExecutorRetriesTransientFailureAndPersistsAttempts`
prove these paths through the runtime and engine-backed stage boundaries.

## CLI

```bash
xcircuite-flow run \
  --project-root <project-root> \
  --run-spec <run.json> \
  --runtime-config <runtime.json>

xcircuite-flow resume-run \
  --project-root <project-root> \
  --run-id <run-id> \
  --runtime-config <runtime.json>

xcircuite-flow attach-qualification-record \
  --project-root <project-root> \
  --runtime-config <runtime.json> \
  --stage-id <stage-id> \
  --record-reference <qualification-record-reference.json> \
  --out <runtime-with-record.json>

xcircuite-flow validate \
  --run-spec <run.json> \
  --runtime-config <runtime.json>

xcircuite-flow inspect-platform-capabilities \
  --run-id <run-id> \
  --generated-at <timestamp> \
  --test-evidence <readiness-or-test-evidence.json> \
  --out <readiness-report.json>
```

Planning commands operate directly on `.xcircuite/runs/<run-id>/planning/`
artifacts. They provide the Agent-facing repair/improvement surface without
introducing an Agent wrapper.

`initialize-workspace` is the idempotent project lifecycle entrypoint. It creates
or validates the canonical schema-v4 manifest before any database mount is created,
and returns the same schema-v1 secret-free projection used by mount inspection.

Database-bound commands accept `--database-host-config <path>` in the standalone
executable. The schema-v1 host document contains one opaque authorization-subject
scope, provider-side available grants, a project artifact-root identity, and a
canonically ordered set of managed-local SQLite profiles with absolute storage roots.
The composition root constructs `XcircuiteWorkspaceRuntime`, injects the same host into
the typed commands, and closes the artifact-root owner on success and failure. Provider
roots under `.xcircuite` are rejected, and the host document is never copied into the
workspace manifest or canonical design state. Trusted applications may instead inject
the same protocols directly.

The standalone executable has directly completed initialization, security-enabled
managed-local creation, identical-request replay, mount inspection, and exact reopen in
a separate process with matching database, genesis/`main`, and schema-bundle identities.
This smoke confirms the production composition path; it does not replace retained
concurrency, crash, migration, or qualification evidence.

| Command | Writes |
|---|---|
| `initialize-workspace` | Idempotently creates or validates `.xcircuite/project.json` through `XcircuiteWorkspaceStore`, then returns the canonical secret-free mount projection. It does not select a provider, create a database, or persist host authorization. |
| `create-database` | Schema-v1 lifecycle request/response surface. An injected `XcircuiteFlowCLIDatabaseCreating` host binds the exact project root, selects the declared provider profile, creates the registration-bound database, verifies database/genesis/`main` identity, exact requested authorization, and every required capability, and only then atomically persists the secret-free mount. An unknown create outcome returns the original scoped operation and request digest without changing the manifest; a post-create mount-persistence failure reports the durable database identity and request digest for exact replay. |
| `open-database-mount` | Read-only schema-v1 mount-open surface. An injected authenticated host opens the canonical manifest, selects one exact mount, requires the exact requested authorization and every required capability, opens the exact `main` revision retained by that workspace session, returns the complete semantic snapshot descriptor, schema, dependency lock, projection semantics, and materialization bindings, then closes snapshot and session in ownership order. It does not resolve `main` a second time. |
| `inspect-database-mounts` | Read-only schema-v1 JSON projection of the canonical schema-v4 workspace database mounts and project identity. It does not open providers or claim availability, effective authorization, or resolved revision evidence. |
| `resolve-database-edit-context` | Read-only schema-v1 request/response surface. An injected authenticated host resolves one exact base revision under caller-fixed edit and dependency budgets, operation identity, and timestamp. It returns a location-independent dependency graph, separate availability/authority evidence, and the exact one-database edit scope without mutating canonical state. |
| `query-database-snapshot` | Read-only schema-v1 request/response surface. An injected authenticated host opens one exact mount and immutable revision, requires the effective read grant, forwards the bounded `DesignQueryRequest`, verifies the returned page against the snapshot, and returns its exact keyset continuation. It never resolves `main` or implicit `latest`. |
| `serve-database` | Binary standard-I/O service surface for one exact authenticated mount. A schema-v1 request fixes the target mount, service/session count, wire-frame, binary query-page, and timeout budgets. Xcircuite composes the provider and subject scope; DesignDatabaseService owns typed sessions and frames. EOF or typed shutdown closes service sessions, the handle, workspace providers, and the artifact root in order. A real child-process fixture passes negotiation, exact main resolution, snapshot open, binary query, shutdown, process exit, and exact reopen. |
| `diff-database-revisions` | Read-only schema-v1 request/response surface. An injected authenticated host opens one exact mount, requires the effective read grant, delegates one bounded `DesignRevisionDiffRequest` to `DesignDatabaseHandle`, and rejects a result for any other exact revision pair. |
| `assess-database-disjoint-merge` | Read-only schema-v1 request/response surface. An injected authenticated host opens one exact mount, requires the effective read grant, delegates one bounded deterministic `DesignDisjointMergeRequest`, and verifies the returned revision set and resource budget. It returns either a typed conflict or a candidate requiring domain semantic validation and never publishes a merged revision. |
| `publish-database-disjoint-merge` | Schema-v1 validated merge-publication surface. An injected authenticated host selects one exact mount, requires candidate-publication plus caller-owned outcome-inspection grants, and submits a candidate bound to one exact persisted validation commit and validated-state revision. An unknown result is reconciled through the same scoped operation and request digest without mutation reissue; the CLI verifies the receipt's validation operation, request, and plan identities. It does not update a named reference or bypass later review/promotion policy. |
| `export-database-revision` | Read-only schema-v1 canonical export surface. An injected authenticated host opens one exact immutable revision and dispatches only to an immutable registered exporter under the caller's page budget. Xcircuite closes the snapshot and workspace session before retaining one content-addressed JSON artifact in the selected run. The canonical registry covers logic, PDK, standard-cell library, circuit, layout, physical, parasitic, timing, and DFT state; named references and database mutation are not accepted. |
| `retain-database-revision` | Schema-v1 exact retention activation. It validates the mounted database and canonical receipt identity; unknown outcomes are reconciled through `retentionStatus` using the same scoped operation and request digest without mutation reissue. |
| `release-database-retention` | Schema-v1 exact claim-generation CAS release. It validates the released revision, state, operation, and canonical outcome digest; unknown outcomes use the same status-only reconciliation path. |
| `inspect-database-retention` | Read-only schema-v1 caller-owned outcome inspection. The database, authorization subject scope, operation identity, request digest, and canonical terminal outcome are checked without issuing retain or release. |
| `inspect-release-bundle` | Read-only schema-v1 exact release-bundle inspection. It requires the selected run to retain the requested bundle binding, verifies that artifact, delegates bundle semantics to `ReleaseEngine`, then requires and integrity-verifies a retained run binding for every declared content identity. It does not issue approval, qualification, retention, or release authorization. |
| `promote-candidate-reference` | Policy-authorized schema-v1 request/response surface. It re-reads and verifies retained DesignFlowKernel decision, authorization, candidate-evidence, exact typed base-to-candidate design diff, and approval bindings; rejects a foreign revision pair before opening the provider; selects one exact mounted handle; and calls `XcircuiteCandidatePromotionExecutor` for grant-checked CAS, exact unknown-outcome reconciliation, and immutable promotion-ledger persistence. It does not expose raw reference CAS. |
| `reconcile-candidate-reference-promotion` | Status-only schema-v1 reconciliation for one retained `outcomeUnknown` promotion record. It verifies the exact record and DesignFlowKernel authorization, queries `referenceStatus` with the original scoped operation and canonical request digest, validates the canonical terminal outcome digest, and retains a new immutable record without reissuing CAS. |
| `inspect-platform-capabilities` | JSON readiness report for platform milestones: standalone local signoff, Agent-operable design loop, human review/audit, standard-format grounding, and post-layout improvement planning; each milestone lists required domains, operations, artifacts, verification gates, regression test evidence, missing items, planned/partial operations, and next actions. Persisted evidence without an in-process runner receipt cannot promote itself to passed; `--test-evidence` accepts either a test evidence array or a previous readiness report, `--execute-tests` executes and verifies declarations, and `--out` atomically retains the report from that invocation. |
| `generate-planning-problem` | `planning/problem.json` from typed intent or diagnostic inputs. Translators produce source-traceable objectives, constraints, risks, verification requirements, and resume state without fabricating actions; only concrete mutation or stage-then-import registrations may add candidate actions. Before publishing the problem, the command retains the same registry projection as its exact action-domain snapshot and verifies every proposed action against registration kind, handler version, and handler identity. Missing or mismatched executable registration fails typed without publishing the problem. |
| `audit-problem-translation` | `planning/problem-translation-audit.json` with source-to-objective/action/constraint/goal/gate coverage, uncovered source refs, orphan problem elements, blocking diagnostics, and next actions before planner execution |
| `validate-planning-problem` | `planning/problem-validation.json` with schema/reference, assumption/risk, objective/action-domain, verification-gate, and freshly refreshed translation-audit diagnostics before planner execution |
| `generate-candidate-plan` | Immutable, content-addressed `planning/generated-candidate-plans/<sha256>.json` and `planning/generated-symbolic-planner-traces/<sha256>.json` artifacts from typed planning problems and their exact retained registry projections. Missing, integrity-invalid, or unexecutable action-domain bindings fail typed; selected-step assumptions and risk classifications remain available for review. |
| `symbolic-planner-feature-matrix` | symbolic planner coverage matrix with required corpus validation tags, implemented/planned coverage tags, evidence refs, and remaining work; corpus assessment validates suite and case coverage tags against implemented matrix entries |
| `export-symbolic-planner-problem` | `planning/symbolic-planner/domain.pddl`, `planning/symbolic-planner/problem.pddl`, and `planning/symbolic-planner/pddl-export.json` for external symbolic planners; blocks when the freshly refreshed translation audit is blocking |
| `run-symbolic-planner-solver` | `planning/symbolic-planner/solver-run.json`, `solver-stdout.txt`, `solver-stderr.txt`, `solver-plan.txt`, and imported `planning/candidate-plan.json` from a timeout-bounded external PDDL solver process |
| `validate-symbolic-planner-solver` | `planning/symbolic-planner/solver-validation.json` containing domain validation from expected action, goal coverage, certificate, proof, and optimality checks; it does not issue tool trust or qualification |
| `assess-symbolic-planner-solver-corpus` | `.xcircuite/assessments/symbolic-planner/<suite-id>/solver-corpus-assessment-suite.json` plus `solver-corpus-assessment.json` with reproducible suite input, required coverage tags, multi-case pass rate, and per-case validation refs; ToolQualification remains the sole issuer and validator of qualification records |
| `import-symbolic-planner-plan` | `planning/symbolic-planner/solver-plan.txt` and risk-projected `planning/candidate-plan.json` from a PDDL-compatible external solver plan |
| `generate-parameter-candidates` | `planning/parameter-candidates.jsonl` and `planning/parameter-candidate-search-trace.json` from bounded `parameterBounds` hints, including `adaptive-bounded-refinement` and `feedback-aware-bounded-refinement` ordering |
| `synthesize-parameter-candidate-plan` | risk-projected `planning/candidate-plan.json` from a selected bounded parameter candidate, skipping rejected candidates from `planning/rejected-plans.jsonl` unless explicitly included and returning a `costModel`-weighted feedback selection trace |
| `approve-candidate-plan-risk` | `.xcircuite/runs/<run-id>/approvals/<approval-id>.json` using the shared `FlowApprovalRecord` schema |
| `execute-candidate-plan` | With an injected authenticated database host, reads one exact schema-v2 candidate-plan binding and runtime spec, selects the plan's exact target mount, executes the registered compiler through `DesignDatabaseHandle`, reconciles the commit outcome, requests one bounded exact base-to-candidate diff after a successful commit, and retains immutable mutation-plan, commit-execution, and `.designDiff` artifacts plus one idempotent run-action edge. A stage-then-import registration requires `--import-source-run-id`, resolves its unique succeeded result and all referenced artifacts from that separate terminal source run, and retains a candidate-local typed bridge as the action input while preserving the exact source bindings in lineage. The standalone executable obtains the same host through `--database-host-config`; omission remains a typed unavailable result. |
| `verify-candidate-plan` | Requires one exact `XcircuiteVerificationDispatchRequest` and runtime spec, dispatches every typed requirement through `XcircuiteVerificationDispatcher` and `XcircuiteFlowRuntime`, and retains the exact dispatch result plus content-addressed evidence. It does not read a schema-v1 workspace candidate or invoke an Engine directly. |
| `run-numeric-repair-loop` | Requires an authenticated database host, one exact edit-context request, one runtime spec, and one integrity-verified SPICE source binding. It generates bounded candidates, gives every mutating iteration a deterministic child run and independent scoped database operation against the same exact base, compiles a registered schema-v2 mutation plan, submits and reconciles it through `DesignDatabaseHandle`, and dispatches CoreSpice plus LVS only through the common FlowRuntime. It retains an immutable project-level candidate set and loop record containing exact plan, receipt, candidate-diff, verification, and diagnostic bindings. Candidate preparation and verification-dispatch failures terminalize the child ledger instead of leaving a created run or reporting success. |
| `assess-verified-improvement-corpus` | `.xcircuite/assessments/verified-improvement/<suite-id>/corpus-suite.json` and `corpus-report.json` with typed DRC/LVS/PEX/numeric-loop outcome assessment; it does not issue tool qualification |
| `run-selected-suggested-action` | Resolves a ready `review.selectSuggestedAction` record and validates its run binding. Semantic verification selections cannot fabricate exact candidate, revision, graph, or runtime artifacts and therefore fail typed; mutation and verification proceed only through the explicit schema-v2 database and dispatch commands. |

`XcircuiteFlowCLISupport` is also published as a library product for trusted
local hosts such as circuit-studio. A host resolves
`XcircuiteResolvedSuggestedAction` once and calls
`XcircuiteFlowCLICommand.dispatchResolvedSuggestedAction(_:context:)`, or calls
`XcircuiteFlowCLICommand.run(arguments:context:)` directly with an
`XcircuiteFlowCLIDatabaseCreating` and/or
`XcircuiteFlowCLIDatabaseHosting` implementation. The supplied
`XcircuiteFlowCLIWorkspaceRuntimeHost` binds both protocols to one standardized
project root and one `XcircuiteWorkspaceRuntime`; it does not choose credentials,
authorization policy, or provider configuration. The standalone composition root
constructs this host only from an explicit schema-v1 host configuration and keeps
omission or malformed configuration as typed failure. Operation
selection and artifact persistence remain owned by Xcircuite instead of being
copied into the UI layer.

Shared-service transport does not introduce an Xcircuite service facade.
`DesignDatabaseService` owns exact leased database sessions, bounded in-flight work,
snapshot IDs, disconnect draining, and commit/reference/retention status
reconciliation. Xcircuite remains responsible for workspace federation, provider
selection, exact mount resolution, and the run ledger around those single-database
sessions.

The former pre-DesignDatabase platform-capability report is not retained as
current evidence because its locator-bearing artifact schema predates the
content-identity and availability split. A replacement report must be produced
from schema-current declarations and exact Agent-loop lineage. Until that report
and external `production-qualified-release-flow` evidence exist, current platform
readiness remains blocked; historical native or synthetic execution cannot be
promoted into current production qualification.

The deprecated pre-DesignDatabase execution and verification paths can still use
the fixed `planning/candidate-plan.json` compatibility path. The database-bound
CLI path does not use that selector: it requires an exact retained schema-v2
binding, target database and mount, base revision, dependency-lock root, semantic
graph digest, handler version, and runtime registry. Ambiguous, missing, stale,
cross-run, or tampered input fails typed.

The current pre-DesignDatabase `approve-candidate-plan-risk` path first attests
retained run artifacts and then searches retained verification actions. The
target contract removes time-relative selection: approval names the exact
candidate, verification action, verification artifact, database/base revision,
and dependency graph. An unrelated file, stale verification, changed
dependency, or tampered artifact cannot authorize the candidate.

Default platform-readiness test evidence uses exact Xcode test identifiers,
including the `()` suffix for Swift Testing methods. Every evidence command is
wrapped by a 120-second alarm and runs through `xcodebuild test`. DRCEngine CLI
evidence selects the `DRCCLICoreTests` test target.

The key artifacts for trust review are:

```text
<project-root>/.xcircuite/runs/<run-id>/toolchain.json
<project-root>/.xcircuite/runs/<run-id>/toolchain-profile.json
```

Inspect them to confirm selected/rejected tools, health status, evidence,
qualified corpus/oracle summaries, and the PDK/catalog technology profile used by
DRC/LVS/PEX.

## Contract fixtures

Committed runtime/run spec fixtures live under
`Tests/XcircuiteTests/Fixtures/FlowRuntime/`.

| Fixture | Purpose |
|---|---|
| `qualified-evidence-run.json` | Run spec whose DRC stage requires `requiredQualifiedEvidenceKinds: ["corpus"]` plus `maximumEvidenceAgeSeconds` |
| `qualified-signoff-run.json` | Run spec whose DRC/LVS/PEX stages require qualified corpus evidence |

Regression:

```bash
xcodebuild -scheme Xcircuite-Package -destination 'platform=macOS' \
  -only-testing:XcircuiteTests/XcircuiteQualificationRecordIntegrationTests \
  -test-timeouts-enabled YES -maximum-test-execution-time-allowance 60 test
```

## Engine seams

| Protocol | Implementation |
|---|---|
| `DRCExecuting` / `LVSExecuting` / `PEXExecuting` | Domain engine implementation injected directly into the stage executor |
| `SimulationExecuting` | `CoreSpiceSimulationEngine` — runs CoreSpice in-process, executes the netlist's own `.op` / `.dc` / `.ac` / `.tran` / `.noise` / `.tf` / `.sens` / `.pz` / `.four` / `.mc`, evaluates `.measure` results, and persists real, complex, or Monte Carlo statistics CSV artifacts without silently substituting a different analysis |

The simulation gate compares declared `SimulationMeasurementExpectation`s
(name / target / tolerance) against the netlist's `.measure` results; a missing
expected measurement is a failure (`SIMULATION_MEASUREMENT_MISSING`), not a pass.
Golden waveform regression checks are available through
`SimulationGoldenComparisonService` and
`xcircuite-flow compare-simulation-golden`, producing a JSON report with
required-variable coverage, variable-level deltas, worst points, interpolation
policy, and gate violations.
Checked-in simulation corpus assessment is available through
`SimulationGoldenCorpusRunner` and
`xcircuite-flow assess-simulation-golden-corpus`, which run SPICE netlists,
compare produced waveforms against golden CSV baselines, and retain per-case
candidate waveform / comparison artifacts as canonical `ArtifactReference`
values with coverage tags. The corpus report does not define its own artifact
reference shape. The default artifacts are stored under
`.xcircuite/assessments/simulation-golden/<suite-id>/`. This canonical
representation is simulation golden corpus report schema version 2.

## Support types

| Type | Responsibility |
|---|---|
| `SignoffToolDescriptors` | Tool descriptors for layout commands, Native DRC/LVS backends, CoreSpice simulation, and PEX backends |
| `StageArtifactReferenceBuilder` | Builds `ArtifactReference`s for stage outputs (artifact ID, path, kind, format, digest) |
| `XcircuiteRuntimeError` | Typed runtime failures |

## Build & test

```bash
swift build
perl -e 'alarm 420; exec @ARGV' xcodebuild test \
  -scheme Xcircuite-Package \
  -destination 'platform=macOS' \
  -only-testing:XcircuiteTests/<FocusedSuite>
```

Use focused suites while iterating and the repository shard matrix before
release. Historical test counts are not current evidence. A passing bounded
matrix is package-integration evidence, not foundry or process qualification.
