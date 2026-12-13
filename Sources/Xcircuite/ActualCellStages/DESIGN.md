# Actual Cell Stages

## Purpose and Scope

The current executable surface consists of source simulation, actual-cell
synthesis and checked mapped equivalence. The former metadata-only
`logic.lower` adapter is retired rather than wrapped in an unsupported executable
stub. Callers supply original source bundles, actual selected Liberty where
mapping is requested, and explicit Runtime limits; draft canonical snapshots do
not manufacture these facts. Historical metadata remains available to the
workspace's read-only artifact inspection, without execution or release promotion.

Compose source synthesis, four-state simulation and checked receipt replay with flow execution. Parent: [Xcircuite module](../DESIGN.md). No children.

## Responsibilities and Boundaries

Resolve exact flow inputs, record candidate consumption, invoke LogicEngineRuntime, retain immutable results and report typed stage failure. Runtime owns elaboration, real-cell semantics, proof checking, STA and artifact closure verification. The current factory and direct composition use the same Runtime adapters. The retired synthesis, simulation and structural-equivalence adapters are removed; they had no production callers in the workspace.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Module](../DESIGN.md) | parent | Flow artifact and cancellation contracts | Host composition | Preserve candidate lineage |
| [Runtime](../../../../../Products/LogicEngine/Sources/LogicEngineRuntime/DESIGN.md) | depends on | Synthesis v5, simulation v4, equivalence v3 and exact receipt/acceptance loaders | Functional computation and checked replay | Decoded result flags grant no proof authority |

## Architecture

```text
Flow request -> exact inputs -> candidate consumption -> Runtime -> immutable artifacts -> integrity gate
Receipt replay -> Runtime checked loader -> source/library/netlist/RUP verification -> flow observation
Simulation -> exact executed request + specification -> independent replay -> assessed pass/failure/unassessed -> scoped gate
```

## Contracts and Invariants

A successful synthesis stage includes a checked actual-cell receipt and standard structural Verilog. Simulation requires explicit schema4 events and defaults to `requirePassed` specification acceptance. Its root-bound Runtime loader independently replays the exact executed request before a specification gate can pass. Explicit `executionOnly` permits observations without a specification, using only an `.execution` gate and an unassessed diagnostic; a supplied failed specification fails under both policies. Equivalence requires v3 receipt replay and succeeds only after independent checker admission. Replay records the receipt's complete input and proof closure. Result JSON never constructs a checked proof. Legacy structural evidence cannot pass the release functional-equivalence axis. Functional success does not grant production qualification or release approval.

## Runtime Flows

Cancellation propagates through the flow boundary. Kernel failures become failed stages; no successful result artifact is published before Runtime returns. Run IDs must match. Runtime writes immutable artifacts; the host persists its result observation immutably.

## State, Ownership, and Lifecycle

Stage adapters are immutable Sendable values. Runtime actors own each invocation's I/O and exclusive kernel context. No stage shares mutable simulation state.

## Failure, Concurrency, and Constraints

Explicit caller limits remain required in Runtime requests. Unsupported legacy schemas, absent source/event contracts, missing exact inputs and corrupt receipts fail before success gates. Host file reads remain inside the project/run roots.

## Verification and Change Impact

Tests in [XcircuiteTests](../../../Tests/XcircuiteTests) exercise source synthesis/save/replay with and without requested Native STA, including port aliases and both binary
constant drivers, default
factory selection and corrupt-proof rejection. Candidate input consumption must
contain each exact reference once, including a library shared by mapping and STA. The LogicEngine Runtime API and process CLI regressions own lower semantic proof. Changes to request schemas or receipt closure require stage and release-intake revalidation.

`LogicSimulationAcceptanceFlowTests` owns stage acceptance, explicit execution-only
policy, candidate input identity, failure diagnostics and retained closure checks.
Its opt-in `LSI_SIMULATION_FLOW_CLI` / `LSI_SIMULATION_FLOW_OUTPUT` test invokes the
built executable after an actual failed initial run and checks the same run and
plan for passed, failed, unassessed, stale and tampered specification cases.
Valid specifications reach an output-availability failure before repair; the stale
specification is refused before output publication on both invocations.
These checks do not fabricate qualification or release approval.

Release intake receives a root-bound Runtime receipt loader and caller-owned resource limits. It compares the independently reloaded request and receipt with the result envelope, verifies the full retained source/library/netlist/proof/STA closure, and binds the release design to the exact mapped netlist. ToolQualification and release authorization remain independent gates. Legacy structural sources explicitly produce blocked scope.

Simulation records the original request and immediate immutable selectors,
including the receipt and specification, as candidate consumption before execution.
The candidate wrapper preflights all declared inputs before execution. Independent
Runtime replay closes all internal operational inputs reached from those selectors;
the host retains the checked bindings for exact availability and release intake.
Existing run bindings preserve their original producers. Newly exposed internal
reads have `consumed-input` logical IDs and no invented simulation producer; their
original artifact descriptors and selector-bound identities remain unchanged.
Additional checked availability is considered only for an absent run reference;
an existing ambiguity, corrupt source or root-access failure is never bypassed.
Checked consumed local-file-system bindings are localized through the host's
project path boundary and identity measurement; output-relative reads use the same
explicit raw-directory root supplied to Runtime. Output binding conversion retains
its workspace-root requirement; an outside-project input is rejected.
Runtime retains the rewritten executed request, observations and
acceptance as immutable output closure. The loader compares the executed request
after output-directory resolution, checks all retained digests, replays the source
or mapped receipt, and re-evaluates assertions. The stage additionally compares
the loaded producer, operational inputs, assessment and observations with the
returned result envelope. Failed and unassessed results retain their raw artifacts
and violation diagnostics. Release acceptance remains a separately owned intake
contract; stage success never constructs qualification or approval.

Database registration injects the existing NativeLogicActualCellDatabaseLoader with the same root-bound checked Runtime and caller-owned limits. Metadata-only registration may omit the loader, in which case actual-cell import fails explicitly. The host neither constructs checked proof values nor reimplements lower proof or STA semantics.

The `logic.actual-cell-artifacts` facet uses the existing canonical
`logic.equivalence` verification contract: the current executor retains
`logic-equivalence-result` only after receipt replay and checked proof admission,
and the candidate wrapper binds its exact result and consumed inputs in
`logic.equivalence-candidate-attestation`. Database admission still invokes the
actual-cell loader independently. The ordinary human review and approval
requirements remain mandatory; structural metadata is not an alternative.

The retired adapter and metadata engine public types are no longer exported.
Existing clients use Runtime request v5/v3 and the current stage types. Historical
passive evidence DTOs remain under their separate owners and cannot establish
actual-cell proof. Removal does not upgrade old artifacts.

Candidate replay records one complete, ordered input closure after checked load
and before publishing its observation. Its declaration includes request, receipt,
original source/library inputs and all receipt artifacts. Current stage tests
retain signed source simulation, exact candidate attestation, corrupt proof and
old-schema refusal. The multi-engine review/resume fixture uses source simulation
with explicit events rather than a retired execution graph evaluator.

Current Runtime algorithm-v5/schema-v2 receipts are required. Native STA static endpoint evidence is retained through candidate replay; decoded nil slack is not a stage acceptance shortcut.

The source-to-replay flow also exercises false path, multicycle and max/min delay
under the admitted Native STA profile. Excluded timing checks remain raw evidence;
Runtime always repeats independent functional proof and exact STA on candidate replay.

The cleanup checkpoint used the selected XcircuiteTests product. At that historical
checkpoint, the migrated EndToEnd fixture reached source simulation and layout,
then its unchanged physical floorplan PDK fixture failed before review/resume;
that fixture is not the current integrated physical acceptance proof. The old
all-test-product SPICE API failure is also a historical observation.

Current selected products compile and execute the actual-cell source/replay tests
and the separately owned [physical candidate lifecycle and built CLI proof](../../../Tests/PhysicalInverterPhysicalCandidateFlowTests/DESIGN.md).
The latter verifies native PEX/SPEF-to-STA, DRC, LVS, physical review, exact
same-candidate availability repair, rejected decision revision and successful
same-run resume. These are distinct consuming premises. They do not claim a
single actual-cell-to-tapeout flow, genuine process qualification or publication.
