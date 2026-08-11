# Xcircuite Remaining Tasks

Updated: 2026-08-11

Xcircuite has broad headless runtime, ledger, stage-executor, planning,
qualification-handoff, review, resume, and release composition. Project-manifest
schema version 4 persists a canonical, secret-free database mount contract through
public cross-process-locked atomic mount operations. The first explicit workspace
runtime now resolves immutable provider bindings, opens DesignDatabase Runtime handles,
preserves optional failures, and owns provider shutdown. Exact recursive dependency
resolution and canonical graph/evidence construction are implemented. Both generic
acceptance corpora now execute through candidate, verification, approval, promotion,
release, and retention. Lifecycle stress coverage, provider qualification, and
production-qualified external-tool lanes remain open.

## P0: DesignDatabase workspace integration

| ID | Priority | Owner | Task | Exit criteria |
|---|---|---|---|---|
| XCI-DB-00 | P0 | Package integration | After the CircuiteFoundation and DesignDatabase changes are committed, advance both remote revision pins before publishing the Xcircuite manifest change. | An isolated checkout resolves the pinned commits and runs the manifest contract tests without LSI sibling-path overrides. |
| XCI-DB-01 | P0 | Xcircuite composition | Activate the implemented versioned workspace mount manifest by resolving provider profiles and opening exact expected database identities. | Manifest decode and atomic updates reject duplicate aliases/IDs and malformed mount tokens with typed diagnostics. Runtime open additionally rejects wrong database identity, unsupported provider/feature, unauthorized grant escalation, and unavailable required mounts. Exact comparison revisions are snapshots from one mount, not duplicate mounts. No DesignDatabase page, index, WAL, or recovery state is stored under `.xcircuite`. |
| XCI-DB-02 | P0 | Xcircuite dependency resolver | Resolve the target revision's canonical direct dependency lock through mounted providers. | Resolution starts from one exact root revision, rejects `latest`, emits a location-independent semantic graph digest from exact targets/schema/feature/interface/retention-contract identities, and emits separate resolution evidence for mounts/providers/effective grants/current availability/budgets/provenance. |
| XCI-DB-03 | P0 | Xcircuite command admission | Introduce a command envelope that binds exactly one writable database, one exact base revision, one dependency-lock root, one operation ID, and resource budgets. | Every mutating command and every mutating numeric-loop iteration is admitted as one separately receipted single-database child operation; attempts at cross-database mutation fail before execution. |
| XCI-DB-03R | P0 | Xcircuite operation registry | Register concrete production mutation and stage-then-import handlers, their plan compilers/import planners, target facets, handler versions, and verification requirements. | The production registry contains at least one behaviorally tested concrete handler; planner/CLI construction receives that exact registry; stage-only and policy operations remain non-mutations; an empty or unmatched registry fails typed and never falls back to legacy fabricated actions. |
| XCI-DB-04 | P0 | Xcircuite planning/review | Replace sole-candidate, fixed-name, mutable-ledger, and time-relative selection in authoritative mutation/approval paths. | Execution, verification, approval, and resume bind exact action, candidate artifact, target database, base revision, dependency graph, and verification evidence. Missing, ambiguous, stale, or changed bindings fail typed. |
| XCI-DB-05 | P0 | Xcircuite session lifecycle | Own provider session creation, database handle/snapshot/page/operation lifetime, cancellation, close, and cleanup ordering. | Provider session owns the public-framework container; strong session leases prevent children from outliving it; shutdown rejects new children, drains pages/operations/snapshots, closes handles, detaches Runtime, then closes the container; partial-open and cleanup failures are retained as structured run diagnostics; credentials never enter canonical revisions or ledger artifacts. |
| XCI-DB-06 | P0 | Xcircuite ledger | Bind database operations to auditable run artifacts. | The ledger retains the exact base revision, dependency-lock root, semantic dependency-graph digest, separate resolution-evidence digest, admitted plan digest, candidate revision, complete database+subject-scope+local-ID operation reference and receipt, design diff, verification evidence, and reference-promotion result without duplicating canonical database state or credentials. |
| XCI-DB-07 | P0 | Xcircuite / ReleaseEngine | Orchestrate multi-database ECO and release without a distributed transaction. | Child changes commit independently; parent candidates explicitly repin changed child revisions; ReleaseEngine receives an immutable bundle of exact database revisions and external artifact identities and independently validates approval/evidence. |
| XCI-DB-08 | P0 | Xcircuite policy | Separate mount availability, feature capabilities, and database authorization grants. | Read, propose-candidate, promote-reference, retain, inspect-own-operation-outcome, and administer are authorization grants, not feature capabilities; workspace configuration cannot grant authority absent from the provider/session result; operation identity is database + stable opaque subject scope + local ID, same local IDs across scopes do not collide or disclose, caller status requires exact scope plus inspect-own-operation-outcome, administrator status names an exact scoped reference, and lost outcomes are reconciled before policy advances. |

The persisted portion of XCI-DB-01 and XCI-DB-08 is implemented by
project-manifest schema version 4. Mount identity, aliases, provider profile
references, logical availability references, expected database identities,
requested authorization, required feature capabilities, necessity, and cache
policy are validated and encoded without credentials or live session state.
`upsertDatabaseMount(_:)`, `removeDatabaseMount(_:)`, and
`replaceDatabaseMounts(_:)` re-read the latest manifest under the shared
cross-process workspace lock and atomically replace only the mount catalog.
Typed mount decoding failures are preserved through workspace loading.
`XcircuiteDatabaseProviderRegistry`, `XcircuiteWorkspaceRuntime`, and actor
`XcircuiteWorkspaceSession` now provide explicit provider resolution, expected-database
and capability probing through `DesignDatabaseRuntime`, required/optional mount
semantics, partial-open cleanup, and idempotent shutdown. The managed-local profile uses
only public `DBContainer.sqlite` composition and deterministic logical-locator mapping.
Partial-open and shutdown cleanup failures now retain an immutable provider-profile plus
reason value through Runtime errors, session termination, and every database-bound CLI
failure path instead of discarding the provider close reason.
Exact consumed revisions and effective grants are now recorded in resolution evidence.
The recursive resolver re-hashes every direct lock and transitive semantic identity,
verifies exact artifact bytes through the bounded Foundation access contract, and
requires injected interface and retention receipts for every edge. Resolution-evidence
schema version 4 derives aggregate artifact byte/page/work/time consumption from those
receipts and enforces the budget across all artifacts in one resolution, not independently
per artifact. The two-artifact success and aggregate-byte-overrun test fixture compiles,
but its package-level behavior test has not completed within the bounded test window.
Retained behavioral
execution, page/operation lifetime stress coverage, cleanup ledger persistence, and
provider-profile qualification remain incomplete, so XCI-DB-01, XCI-DB-05, and
XCI-DB-08 stay open.

`XcircuiteWorkspaceRuntime` now accepts immutable schema integration contributions rather
than a prebuilt registration bundle; `XcircuiteDesignDatabaseRegistrationBuilder` is the
sole bundle construction point. It composes nine canonical domain contributions and one
compatibility-only OpenDB identity-binding contribution. The compatibility contribution
does not replace canonical domain state and is intentionally absent from the planner's
canonical mutation registry. Candidate schema v2 additionally binds an exact mutation-input
artifact and payload budget. The candidate executor opens and verifies the exact base
snapshot, lends it to the registered compiler or import planner for bounded semantic
queries, closes it on every outcome, submits one bounded `DesignMutationPlan`, and
reconciles unknown outcomes. Initial and reconciled outcomes are now accepted only when
their database, authorization-subject scope, operation ID, request digest, plan/base,
schema, dependency root, and semantic graph match the submitted operation exactly;
foreign receipts and unknown results fail typed before persistence. The detached artifact
store repeats the plan/receipt schema and scope checks. A committed result now triggers
one bounded `DesignDatabaseHandle.diff` request derived from the exact base snapshot's
schema facet count. The executor rejects a diff for another revision pair or resource
budget, while rejected and unresolved outcomes carry no diff. The store retains the
typed `.designDiff` as a third immutable candidate artifact and includes it in the same
idempotent action edge. A post-commit diff failure retains the exact committed operation,
request digest, and candidate revision in its typed error. The focused success and mismatch
paths execute behaviorally through the database-bound CLI suite. An
immutable schema-and-facet compiler-factory registry
selects the domain compiler during canonical registry construction. Logic now supplies
the first domain-aware stable-object compiler for RTL, gate, and power-intent facets;
the executor now returns and separately persists the complete mutation plan, commit
execution, and exact revision diff so the plan-to-receipt-to-diff lineage edge is not
reduced to digests. Retained
compositor-owned registry execution evidence remains. Operation readiness can no longer be
advanced with manually supplied operation-key sets: behavioral state requires re-read,
digest-verified execution artifacts bound to the exact handler, and production state
additionally requires replayed ToolQualification evidence with a matching capability,
real PDK scope, and independent oracle. Runtime-spec composition now assembles concrete
stage registrations and eleven canonical single-facet mutation registrations, blocks each
mutation whose exact verification stage is absent, and injects the same registry into the
planning CLI when a runtime configuration is supplied. Layout-command and DFT
scan-insertion now have concrete stage-then-import registrations backed by
domain-owned pure import planners. The CLI resolves the unique succeeded stage
result and every referenced artifact from a separate terminal source run before
invoking the import planner; it alone issues the non-decodable verified capability
accepted by the candidate executor, so a naked or caller-decoded stage result is not
a commit input. The candidate run retains a typed bridge to the immutable source run
instead of rewriting or extending the terminal source ledger. Retained
behavior execution from every production handler and full production
stage-then-import coverage remain, so XCI-DB-03R stays open.

The database-bound verification dispatcher now invokes only the common
`XcircuiteFlowRuntime` boundary, re-reads the persisted commit execution, and requires
content-addressed stage attestations bound to the exact candidate revision, semantic
graph, commit receipt, stage inputs, outputs, and evidence type. DesignFlowKernel now
persists generic per-stage input bindings in run-plan schema version 2 and passes only
the target stage's bindings into its executor context. Xcircuite validates a typed,
content-addressed candidate context before dispatch, and its runtime decorator emits an
attestation only when the executor has retained an exact input-consumption receipt
bound to the current typed execution-attempt ID. Candidate-context schema version 2 now
separates exact materialized artifacts from prior-stage output selectors. Selectors are
admitted only when they name a concrete artifact in an earlier declared stage; execution
resolves them from the retained succeeded stage result, while post-run dispatch resolves
and verifies them independently before accepting the attestation. Logic synthesis and
equivalence now compile as one retained-result input-lineage path, including exact mapped
design and synthesis-provenance consumption. Every canonical mutation verification
executor now records the exact references it actually resolves, validates, or passes to
its domain engine: RTL verification, logic equivalence, power intent, PDK validation,
standard-view inspection, Logic synthesis, CoreSpice simulation, DRC, LVS, physical
review, PEX, STA, and DFT oracle correlation. RTL mutations now require both lint and
Logic synthesis evidence. Structural-circuit mutations require both CoreSpice and
LVS evidence, while physical-layout mutations require both DRC and LVS evidence; the
shared LVS executor remains the sole execution path for both registrations.
The schema-v1 planning verifier is now symbolic-preflight-only. Its former
post-execution DRC/LVS/PEX/CoreSpice implementations, their direct Engine imports, the
workspace-file candidate executor, and the workspace-file numeric repair runner have
been removed. `verify-candidate-plan` accepts only an exact typed dispatch request plus
runtime spec, while semantic suggested actions that lack those exact artifacts fail
typed before workspace mutation. The retained planning draft remains review input and
cannot be executed as canonical state.
Canonical verification requirements now name each executor's real result logical ID,
and the operation registry is the sole projection source for attestation extractors;
conflicting contracts for one stage fail registry construction. The two required
acceptance-corpus fixtures are now connected through exact database candidates, common
verification dispatch, approval, CAS, retention, release, and artifact-reloading lineage
audit. DesignFlowKernel now
re-reads persisted evidence and approval artifacts and emits a content-addressed policy
decision plus bounded authorization without executing CAS. The approval binds the exact
retained revision-diff binding, the decision digest binds its content identity, and
authorization validation rejects a substituted diff request. Xcircuite retains CAS,
provider-grant checking, outcome reconciliation, and ledger ownership. The concrete
promotion executor now requires promotion plus caller-owned outcome-inspection grants,
validates returned CAS identities, reconciles an unknown result under the same scoped
operation/request digest, and persists initial/final state through the concrete workspace
ledger. Verification evidence, DesignFlowKernel policy output, and validated exact
release bundles now have separate immutable workspace artifact stores. A protocol-first
lineage assembler resolves the actual operation registration, validates every existing
planning-to-release edge, and persists one content-addressed lineage artifact without
taking execution or policy ownership. The lineage store verifies every exact reference
and captures references not already retained by the target run into immutable run-local
availability as explicit action inputs before retaining the lineage artifact as a separate
action output. Produced-output and captured-input admission remain distinct and reject a
role or action-membership mismatch before publication. Production stage
coverage is therefore incomplete rather than silently attested. Agent-loop lineage
schema version 7 now re-reads every retained artifact, requires the exact typed
base-to-candidate revision diff and its release retention, reconstructs and re-hashes direct
and transitive dependency identities, requires exact dependency content plus one matching
interface and retention record per edge, decodes approvals against the exact candidate
evidence and exact diff binding, verifies the decision-bound diff identity,
evidence, and replays canonical qualification records plus their supporting artifacts
while distinguishing behavioral from production qualification. The bounded combined
behavioral test now executes both required corpus lineages and reloads their persisted
artifacts. This credits the exact execution/verification/approval/CAS/release connection
for XCI-DB-04 and XCI-DB-06 at the behavioral lane; installed-tool production
qualification remains separate and does not inherit that result.

For a stage-then-import operation, schema version 7 additionally requires the
candidate-local typed bridge, exact terminal source-run identity, retained
`FlowStageResult`, every artifact referenced by that result, and the
location-independent import-evidence digest used by `DesignMutationPlan`. The
candidate action records the bridge as its input; the lineage auditor re-opens the
source manifest and verifies source membership. Release retention must contain the
bridge and all source content identities, qualification covers the import stage as
well as post-candidate verification, and readiness stage coverage is their union.
Regular mutation lineages reject the same fields instead of accepting unrelated
stage evidence. Missing, nonterminal, cross-run, over-budget, tampered, or unretained
import evidence fails typed before readiness can advance.

The `sky130A-open-reference-v1` RTL acceptance fixture creates an explicit
dependency-only candidate that pins the exact PDK content, promotes that seed revision
separately, resolves and verifies the PDK artifact through the workspace runtime, and
retains its interface evidence through lineage schema version 7 and the exact release
bundle. It dispatches all nine corpus-required stage families through FlowRuntime with
exact candidate contexts and content-addressed attestations. The fixture uses the
security-enabled managed-local provider and fails typed if the public authorizer inherits
the Runtime's internal storage-administrator role.

The `sky130A-open-reference-dft-v1` fixture independently seeds coherent PDK,
standard-cell-library, RTL, and gate facets in one DesignDatabase, retains a terminal
scan-insertion source run, and invokes the production DFT stage-import planner to publish
an exact `dft.design` candidate without changing `main`. It then dispatches the six DFT
corpus verification stages, records human approval, performs provider-authorized CAS,
retains the candidate revision, builds an exact release bundle, and re-opens every
schema-v7 lineage artifact. The deterministic corpus executors establish only the
behavioral connection contract; they do not qualify installed tools, a real PDK, or an
independent production oracle. This fixture uses the same security-enabled provider and
public-authorizer isolation assertion as the RTL corpus.

The `agent-operable-design-loop` assessor now enforces those two exact corpus identities
after individual lineage auditing and registry-projection validation. It requires the
full stage-family set for each corpus and rejects missing, ambiguous, or incomplete
coverage with typed diagnostics. A positive fixture now proves that exactly one complete,
artifact-audited lineage for each corpus clears all corpus-specific diagnostics; it does
not substitute inventory counts or test identifiers for the retained edges. Release and
retention remain exact lineage edges. The combined database-bound fixture completes its
bounded behavioral execution for both corpus identities in this worktree. The action-domain
snapshot now projects both mutation and stage-then-import registrations from the same
executable registry, preventing the DFT import operation from disappearing during
readiness assessment. Planning-problem publication now retains that exact registry
projection before publishing the problem and rejects any proposed action whose
registration kind, handler version, or handler identity does not match the retained
snapshot. Candidate generation, symbolic export, validation, and translation audit no
longer synthesize a missing or integrity-invalid action-domain snapshot. Production
readiness additionally remains blocked until installed tools, a real PDK, and independent
oracle evidence make every required operation `productionQualified`.

Process qualification evidence construction now joins every location-independent
`ArtifactReference` in the ToolQualification build request to one exact
`FlowArtifactBinding` supplied through the target stage's DFK input contract. Missing
or ambiguous availability blocks typed, while admitted artifacts are read through the
injected infrastructure's bounded Foundation access path. The build request itself is
fingerprinted and re-read through the same verified binding path instead of direct file
I/O. This removes the deprecated workspace-root reader from the production stage.

## P1: qualification and operability

| ID | Priority | Owner | Task | Exit criteria |
|---|---|---|---|---|
| XCI-DB-09 | P1 | Xcircuite integration | Provide developer- and Agent-operable commands for mount inspection, exact graph resolution, snapshot query, candidate submission, validated disjoint-merge publication, reference promotion, and release-bundle inspection. | Each command has structured input/output, typed failure diagnostics, bounded execution, fixtures, and replayable evidence. |
| XCI-DB-10 | P1 | Xcircuite integration | Qualify local, portable, and shared provider profiles independently. | Each profile proves identity, durability, snapshot lifetime, cancellation, close, resource budgets, concurrent readers/writers, crash/reopen, and unsupported-capability behavior. A profile failing required concurrency or durability is rejected rather than bypassing the framework. |
| XCI-PLN-01 | P1 | Planning integration | Retain behavioral coverage for every immutable translator and its executable-action projection. | Initial intent plus DRC, LVS, PEX, simulation, logic, RTL, DFT, physical, timing, electrical, and release diagnostics now translate to source-traceable objective-only drafts; unknown diagnostics fail typed; concrete registered proposers are the sole source of candidate actions. The default generator and planning CLI use this contract and fail before persistence when the supplied registry is empty, blocked, or has no matching executable mutation. Retained source-to-action behavioral corpora for every family and production qualification remain. |

XCI-DB-09 now has one idempotent workspace-initialization surface, nine read-only
surfaces, one database-creation surface, two
retention-lifecycle mutation surfaces, one policy-authorized reference mutation
surface, one validated disjoint-merge mutation surface, and one status-only promotion
reconciliation surface. `initialize-workspace`
idempotently creates or validates the canonical schema-v4 project manifest and returns
the same schema-v1 secret-free projection used by mount inspection; its fresh and
existing-manifest fixtures execute behaviorally. `create-database`
accepts a schema-v1 registration-bound request through an injected creator, verifies
the exact database/genesis/`main` identity, requested authorization, and required
capabilities, and atomically
persists the secret-free mount only after a known successful creation. An unknown
creation outcome returns its exact scoped operation and request digest without changing
the workspace manifest. If database creation succeeds but mount persistence fails, the
typed error retains the durable database identity and request digest required for exact
replay. `open-database-mount` revalidates the mounted handle's database identity,
requested authorization, and required capabilities, then opens the session-retained
exact `main` revision for one
mount, returns its semantic state/schema/dependency/projection metadata, and owns
snapshot-before-session cleanup without re-resolving a mutable reference. Their focused
success, authorization-mismatch, unknown-outcome, and exact-open fixtures execute
behaviorally through the database-bound CLI suite.
The standalone schema-v1 composition root now injects the same creator/host protocols
from an explicit subject scope, provider-side grant policy, artifact-root identity, and
managed-local SQLite profile set; it rejects provider storage under `.xcircuite` and
owns artifact-root cleanup. The provider keeps framework security enabled and admits
the dedicated DesignDatabaseRuntime storage role. Its exact create/reopen and
invalid-root fixtures execute behaviorally; a direct standalone initialize/create/replay/
separate-process-reopen smoke has matched the exact database, genesis/`main`, and
schema-bundle identities. Retained behavioral, concurrency, crash, and qualification
evidence remains incomplete.
`inspect-database-mounts` returns a versioned
projection of the canonical secret-free mount manifest without opening a provider or
claiming effective availability, grants, or revisions. `resolve-database-edit-context`
accepts one exact base revision, operation identity, deterministic timestamp, edit
budget, and dependency-resolution budget. It delegates to the workspace session and
returns the location-independent semantic graph, separate availability/authority
evidence, and exact one-database edit scope without mutating canonical state.
`query-database-snapshot` accepts
a schema-v1 envelope containing one exact mount, immutable revision, bounded
`DesignQueryRequest`, and keyset continuation; an injected authenticated host opens that
snapshot, requires the effective read grant, and returns the exact typed page without
resolving `main` or `latest`. `serve-database` binds one exact authenticated mount to the
versioned DesignDatabaseService standard-I/O protocol under request-fixed frame, query,
session-count, and timeout budgets. Its real child-process fixture executes negotiation,
exact main resolution, snapshot open, binary query, typed shutdown, process exit, and
exact reopen; production credential verification and retained lifecycle stress evidence
remain. `diff-database-revisions` accepts one exact mount plus a
bounded arbitrary-revision request, delegates comparison to `DesignDatabaseHandle`, and
rejects cross-mount or mismatched provider output. `assess-database-disjoint-merge`
accepts one exact base, two exact branch revisions, and separate facet/ancestry budgets;
it delegates deterministic assessment to `DesignDatabaseHandle`, validates the returned
revision set and budget, and returns either a typed conflict or a candidate that still
requires domain semantic validation. It never publishes a merged revision.
`publish-database-disjoint-merge` accepts that candidate only with an exact one-parent
`DesignCommitSubmission` and resulting validated-state revision. It requires
candidate-publication and caller-owned outcome-inspection grants, delegates to the
mounted `DesignDisjointMergePublishing` handle, reconciles an initial unknown outcome
through the same scoped operation and request digest without reissuing publication, and
validates the returned receipt's validation operation, request, and plan identities.
Reference promotion remains a separate policy-authorized command.
`export-database-revision` accepts one exact mount, immutable revision, registered
exporter key, and bounded page budget. Xcircuite owns the immutable exporter registry,
exact snapshot/session lifetime, and content-addressed run-artifact persistence, while
each domain integration owns its snapshot reader and canonical state representation.
The canonical registry contains all nine P0 domains and rejects missing or duplicate
exporter keys. The CLI validates that the exporter returns the registered key, schema,
and requested revision before retaining its JSON document; a mismatch closes the
snapshot/session and retains nothing. The registry, success, and mismatch paths execute
behaviorally through the database-bound CLI suite.
`retain-database-revision` and `release-database-retention` use the reusable
`XcircuiteRevisionRetentionExecutor` to validate canonical outcome digests and reconcile
unknown outcomes only through the same scoped operation and request digest, without
reissuing either mutation. `inspect-database-retention` exposes the corresponding
caller-owned status path without mutation.
`inspect-release-bundle` requires the selected run to retain the exact requested bundle,
verifies its bytes, delegates semantic validation to `ReleaseEngine`, and requires one
integrity-verified retained binding for every declared content identity. It does not
issue approval, qualification, retention, or release authorization; the current release
schema also does not carry the original retention request digest needed to recompute a
retention outcome payload during inspection.
`promote-candidate-reference` requires
retained and integrity-verified DesignFlowKernel decision, authorization, exact candidate
evidence, typed base-to-candidate diff, and approval bindings before selecting one mounted
handle. It rejects a foreign diff revision pair before provider open, then delegates CAS,
unknown-outcome reconciliation, and immutable ledger persistence to the existing
`XcircuiteCandidatePromotionExecutor` and never exposes a raw reference update. Their
fixtures execute behaviorally through the database-bound CLI suite. It also has an
injected-host candidate command path described
below. `reconcile-candidate-reference-promotion` accepts only a retained latest
`outcomeUnknown` record and its exact retained authorization, then invokes the
executor's status-only path using the original scoped operation and canonical request
digest. It rejects terminal records before provider open and never reissues CAS.
Canonical database import is connected through the registered stage-then-import
candidate path, and canonical exact-revision JSON export is now explicit. Standard-format
domain export remains a FlowRuntime-stage responsibility; retained behavioral execution
remains.

The transport-neutral service/session implementation remains owned by
`DesignDatabaseService`, not Xcircuite. Its exact database/subject-scope sessions,
bounded in-flight admission, owned snapshot IDs, disconnect drain, and status-only
reconciliation execute through their success/failure fixtures. Xcircuite owns federation
and ledger composition around that service contract; cross-process transport and
deadline/cancellation qualification remain DesignDatabase work.

The public `execute-candidate-plan` command no longer invokes the deprecated
workspace-file executor. `XcircuiteFlowCLISupport` now accepts an immutable injected
database-host context, loads one exact retained schema-v2 plan plus the runtime-spec
registry, selects the exact target mount, executes the typed candidate executor,
reconciles the commit, obtains the bounded exact revision diff from `DesignDatabase`,
and retains mutation-plan, commit-execution, and `.designDiff` artifacts as one
idempotent run-action lineage edge. For stage-then-import operations it also resolves
the unique succeeded result and all result-referenced artifacts from an explicitly
selected terminal source run, then retains a candidate-local bridge plus those exact
source bindings through schema-v7 lineage and release checks. Cross-run candidate
bindings, nonterminal source runs, and conflicting replays fail typed. The standalone
executable now builds the same host from `--database-host-config`; no host configuration
still fails typed before database access. The injected-host success and failure paths
execute behaviorally through the database-bound CLI suite. Other XCI-DB-09 surfaces
remain open.

`run-numeric-repair-loop` now uses the same authenticated database-host boundary.
It requires an exact resolved edit-context request, runtime-spec registry, and
integrity-verified SPICE binding whose content identity matches the canonical
Circuit facet. Every generated candidate is rebased onto a deterministic child run
and a distinct scoped operation while retaining the parent's exact base revision,
dependency root, semantic graph, resolution evidence, and budgets. The registered
Circuit compiler produces a schema-v2 mutation plan, `DesignDatabaseHandle` produces
the receipt and exact revision diff, and candidate verification dispatches CoreSpice
and LVS only through the common FlowRuntime. Candidate preparation and verification
dispatch errors now terminalize the child ledger with typed diagnostics; snapshot
reads close exactly once and preserve a simultaneous read/close failure. The
database-backed success fixture asserts changed candidate state with unchanged
`main` and exact accepted CoreSpice/LVS evidence against an independently persisted
matching layout netlist. A common-verification rejection fixture uses an independently
persisted mismatched layout netlist and requires a typed failed-flow rejection artifact.
The preparation-failure fixture asserts terminal child-run state for a missing exact
parameter owner. All three paths execute behaviorally: exact candidate publication keeps
`main` unchanged, mismatched independent layout evidence rejects verification, and a
missing exact parameter owner terminalizes the child run. Resumable reconstruction of an
existing deterministic child run remains open.

## P2: breadth

| ID | Priority | Owner | Task | Exit criteria |
|---|---|---|---|---|
| XCI-4 | P2 | Xcircuite planning | Broaden symbolic-planner cost, replay, proof, installed-solver, and registry-backed DRC/LVS/PEX corpora. | The `XcircuiteSymbolicPlannerFeatureMatrixProvider.remainingWork` entries are closed by retained real solver/process cases, independent validation, calibrated costs, proof checking where available, and expanded process-family repair coverage. |

## Responsibility boundary

Xcircuite owns workspace composition, mount availability, provider/session
lifetime, concrete `.xcircuite` run-ledger persistence, action/plan artifacts,
review/resume plumbing, and policy integration. DesignDatabase owns canonical
design revisions, dependency locks, semantic indexes, transactions, references,
and database recovery. Domain algorithms and verdict semantics stay in their
engine packages; tool trust stays in ToolQualification; release authorization
stays in ReleaseEngine; human interaction stays in circuit-studio.

XCI-2 and XCI-3 require an installed production tool matrix, exact PDK views,
independent oracle evidence, and release authorization. These inputs are not
bundled in this repository and must not be replaced with native or synthetic
success.

| Former ID | Owner | Required evidence |
|---|---|---|
| XCI-2 | Hosted installed-tool workflow | Exact tool/PDK acquisition evidence and passing production lanes for logic, RTL verification, DFT, DRC, LVS, PEX, physical design, timing, electrical signoff, Xcircuite composition, and ReleaseEngine authorization under one pinned toolchain. |
| XCI-3 | Production process workflow | Real PDK-backed repair-loop fixtures in which DRC/LVS/PEX/timing/electrical diagnostics drive auditable mutations, gate re-runs, rejected feedback, approval/resume, and independent production trust. |

## Completed prior-scope evidence

| ID | Completion evidence |
|---|---|
| XCI-1 | A historical pre-DesignDatabase run covered 15 local lanes, but its locator-bearing report no longer conforms to the current content-identity and availability split and is not retained as current evidence. A new current report must be produced from schema-current declarations and exact lineage; readiness remains blocked without that report and external production-flow evidence. |

## Evidence reviewed

- `README.md`
- `ENGINE_PACKAGE_INTEGRATION.md`
- `docs/flow-runtime-schema.md`
- `docs/hosted-installed-tool-matrix.md`
- `Sources/Xcircuite/XcircuitePlatformCapabilityReadinessAssessor.swift`
- `Sources/Xcircuite/XcircuiteSymbolicPlannerFeatureMatrixProvider.swift`
- Hosted installed-tool GitHub workflow
- Ledger, stage executor, planning, approval, resume, and release paths
- `Sources` incomplete-implementation marker scan
