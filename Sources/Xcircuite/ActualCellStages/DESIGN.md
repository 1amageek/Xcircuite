# Actual Cell Stages

## Purpose and Scope

Compose source synthesis, four-state simulation and checked receipt replay with flow execution. Parent: [Xcircuite module](../DESIGN.md). No children.

## Responsibilities and Boundaries

Resolve exact flow inputs, record candidate consumption, invoke LogicEngineRuntime, retain immutable results and report typed stage failure. Runtime owns elaboration, real-cell semantics, proof checking, STA and artifact closure verification. The current factory and direct composition use the same Runtime adapters. The retired synthesis, simulation and structural-equivalence adapters are removed; they had no production callers in the workspace.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Module](../DESIGN.md) | parent | Flow artifact and cancellation contracts | Host composition | Preserve candidate lineage |
| [Runtime](../../../../LogicEngine/Sources/LogicEngineRuntime/DESIGN.md) | depends on | Request v4/v3, exact receipt loader | Functional computation and checked replay | Decoded result flags grant no proof authority |

## Architecture

```text
Flow request -> exact inputs -> candidate consumption -> Runtime -> immutable artifacts -> integrity gate
Receipt replay -> Runtime checked loader -> source/library/netlist/RUP verification -> flow observation
```

## Contracts and Invariants

A successful synthesis stage includes a checked actual-cell receipt and standard structural Verilog. Simulation requires explicit v3 events. Equivalence requires v3 receipt replay and succeeds only after independent checker admission. Replay records the receipt's complete input and proof closure. Result JSON never constructs a checked proof. Legacy structural evidence cannot pass the release functional-equivalence axis. Functional success does not grant production qualification or release approval.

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

The retained release assembler has no qualified actual-cell release intake yet. Legacy structural sources explicitly produce blocked scope. This is an unimplemented release-integration branch, marked in code; ordinary checked synthesis/equivalence flow success is complete without release authorization.

The retired adapter public types are no longer exported. Existing clients must use
Runtime request v4/v3 and the current stage types. Legacy product APIs used by
lowering, raw evidence and release intake remain under their separate owners;
they cannot establish actual-cell proof. Removal does not upgrade old artifacts.

Candidate replay records one complete, ordered input closure after checked load
and before publishing its observation. Its declaration includes request, receipt,
original source/library inputs and all receipt artifacts. Current stage tests
retain signed source simulation, exact candidate attestation, corrupt proof and
old-schema refusal. The multi-engine review/resume fixture uses source simulation
with explicit events rather than a retired execution graph evaluator.

Current Runtime algorithm-v4 receipts are required. Native STA static endpoint evidence is retained through candidate replay; decoded nil slack is not a stage acceptance shortcut.

The source-to-replay flow also exercises false path, multicycle and max/min delay
under the admitted Native STA profile. Excluded timing checks remain raw evidence;
Runtime always repeats independent functional proof and exact STA on candidate replay.

Cleanup verification uses the selected XcircuiteTests product. The migrated
multi-engine fixture succeeds through source simulation and layout; its unchanged
physical floorplan PDK fixture fails admission before review/resume. Full
multi-engine resume is therefore not claimed by this cleanup. A full all-test-product
build also has a previously recorded unrelated SPICE characterization API failure.
