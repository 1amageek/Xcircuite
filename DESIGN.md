# Xcircuite Host Composition

## Purpose and Scope

Parent: [LSI](../../DESIGN.md). This Swift package owns the `.xcircuite` host runtime,
input resolution, run ledger and domain composition. Its detailed host relationships
are recorded in [platform architecture](../../docs/platform-architecture.md).
Module: [Xcircuite](Sources/Xcircuite/DESIGN.md).
Module: [Database providers](Sources/XcircuiteDatabaseProviders/DESIGN.md).
Test support: [Physical inverter master](Tests/PhysicalInverterTestSupport/DESIGN.md).
Test support: [Physical inverter characterization](Tests/PhysicalInverterCharacterizationSupport/DESIGN.md).
Test support: [Physical inverter electrical law](Tests/PhysicalInverterElectricalTestSupport/DESIGN.md).
Test module: [Physical inverter characterization](Tests/PhysicalInverterCharacterizationTests/DESIGN.md).
Test module: [Physical inverter electrical flow](Tests/PhysicalInverterElectricalFlowTests/DESIGN.md).
Test module: [Physical inverter physical candidate lifecycle](Tests/PhysicalInverterPhysicalCandidateFlowTests/DESIGN.md).
Test module: [Release timing scope admission](Tests/ReleaseTimingScopeAdmissionTests/DESIGN.md).
Test module: [Profile execution](Tests/ProfileExecutionTests/DESIGN.md).
Test module: [Database providers](Tests/XcircuiteDatabaseProvidersTests/DESIGN.md).

## Responsibilities and Boundaries

Xcircuite binds exact domain requests, executes injected engine contracts and
persists request/result/artifact records. It does not own domain algorithms,
DesignDatabase storage, tool qualification policy or release authorization.
The database/provider boundary is owned by the
[workspace design](../../DESIGN_WORKSPACE_ARCHITECTURE.md).

## Related Designs

| Design | Relationship | Contract used | Caution |
|---|---|---|---|
| [LSI](../../DESIGN.md) | parent | System composition | Native closure is not proved by stage wiring |
| [DesignDatabase](../../Foundation/DesignDatabase/DESIGN.md) | depends on | Exact immutable revision and plan | Storage stays in its public database stack |
| [DesignFlowKernel](../DesignFlowKernel/DESIGN.md) | depends on | Lifecycle, gates, approval/resume | Domain completion and policy approval are separate |
| [PhysicalDesignEngine](../../Products/PhysicalDesignEngine/DESIGN.md) | depends on | Request/result and exact bindings | Preserve technology and retained-layout inputs |
| [ElectricalSignoffEngine](../../Products/ElectricalSignoffEngine/DESIGN.md) | depends on | Native topology and explicit sheet-material profile | Preserve actual route width and retain typed unknown failure |
| [Timing integration](../../Integration/TimingDesignDatabaseIntegration/DESIGN.md) | depends on | Exact timing facet schema and runtime adapter | Adopt the same TimingEngine revision |
| [DFT integration](../../Integration/DFTDesignDatabaseIntegration/DESIGN.md) | depends on | Exact DFT facet schema and runtime adapter | Timing integration revision must match the host |
| [PDKKit](../../Foundation/PDKKit/DESIGN.md) | depends on | Current exact manifest handoff; proposed profile admission/consumption | Profile composition remains pending; preserve domain capability and qualification |
| [TimingEngine](../../Products/TimingEngine/DESIGN.md) | depends on | Exact process/corner Liberty admission | Library corner support cannot be inferred from selected global corners |
| [PEXEngine](../../Products/PEXEngine/DESIGN.md) | depends on | Actual native extraction request/result and capture/retry | Exact revision adoption requires real backend evidence |
| [ReleaseEngine](../../Products/ReleaseEngine/DESIGN.md) | depends on | Exact release authorization | A host status cannot promote trust |
| [circuit-studio](../circuit-studio/DESIGN.md) | used by | Canonical ledger and domain results | UI must not replace canonical state |

[Flow CLI support](Sources/XcircuiteFlowCLISupport/DESIGN.md) is a child module
that owns authenticated command and terminal-outcome composition.

## Architecture

```text
Project/mount resolution -> exact domain request -> injected engine
    -> retained result + verified artifacts -> flow gates -> ledger/review/resume
```

## Contracts and Invariants

Changing a domain input binding must update the exact request consumed by the
engine and preserve every other required binding. `PhysicalDesignFlowStageExecutor`
and `PEXFlowStageExecutor` own the corresponding adapters. Physical request
rebinding preserves the complete asset-ID/binding map and exact retained sources.
PDK handoff and replacement admission are owned by the [module contract](Sources/Xcircuite/DESIGN.md#exact-pdk-manifest-handoff).
An explicitly selected layout replaces the template initial snapshot; an unchanged
layout/template preserves its existing authority. The domain constructor retains
layout and process bindings in provenance. A changed PDK/source identity remains
subject to domain admission and cannot silently rebind a canonical snapshot.
Unchanged native PDK availability retains its locator without interpreting its
logical alias as a flow identifier. Produced output IDs are declared by the
physical executor, independently of their storage paths. Host success requires
the owning engine result and artifact-integrity gate; it does not establish
process qualification. Required release observations and exact approval must be
checked by their separate owners.

[TimingSTA](Sources/Xcircuite/TimingSTA/DESIGN.md) owns explicit per-library
corner mappings and request propagation. Selected corners and source mappings
are separate inputs. Runtime specs and direct stage execution use its same
coverage/ambiguity validation; invalid mappings cannot invoke the domain engine
or produce successful timing observations.

XcircuiteSimulationActionDomainSupplement owns every simulation operation that
Xcircuite implements: netlist parameter edits, run summaries and golden or
post-layout comparison. CoreSpice declares only the
operations it executes itself, so an ID absent from its catalog must still appear
in the domain snapshot. XcircuiteSimulationActionDomainOwnershipTests checks this
without a tool catalog and with the linked one.

XcircuiteSignoffStageActionDomain declares, in the `signoff-stages` domain, the
review summaries and artifact gates that the DRC, LVS and PEX flow stages add:
`drc-summary`, `lvs-summary`, `pex-summary` and `pex-flow-artifacts`. The engine
catalogs declare engine output only, so readiness must not expect these names
from them.

## Runtime Flows

[PEX](Sources/Xcircuite/PEX/DESIGN.md) owns explicit native reference-document and configuration identities, bounded immutable capture, and preservation of Core native/calibration contracts. Runtime composition supplies the selected backend explicitly and cannot silently select an external extractor.

Domain stage execution resolves inputs, records the bound request, executes the
domain engine and retains result/artifacts/gates. An authored change must re-run
affected gates before human review and same-run resume. End-to-end native closure
and production approval remain verification obligations in the system task graph.

## State, Ownership, and Lifecycle

Project mounts and artifact availability belong to the host. Canonical design
entities/revisions belong to DesignDatabase. Domain state belongs to engines.
Review and resume refer to immutable artifacts and exact run identity.

## Failure, Concurrency, and Constraints

Input resolution, engine failure, cancellation, integrity mismatch and unavailable
semantics cannot become a passing gate. Process cleanup belongs to the process
boundary; host lifecycle and checkpoint persistence belong to the flow runtime.

Profile stage verdicts and typed failure evidence are owned by the
[ProfileExecution failure publication contract](Sources/Xcircuite/ProfileExecution/DESIGN.md#failure-publication-contract).
Generic flow diagnostics and artifact readers consume this contract without a
DesignFlowKernel schema change.

## Verification and Change Impact

The package manifest consumes the [CoreSpice host deployment contract](../../Products/CoreSpice/DESIGN.md#responsibilities-and-boundaries) through its exact dependency closure. Changes to that contract require resolution and affected host-product verification.

Use affected adapter and flow-runtime tests plus the cumulative exact-input
native repair/review/release check. An engine schema/semantic change affects its
request binder, artifact projections, fixtures and downstream consumers. Package
tests cannot establish the unexecuted production profile.

`ElectricalNativeHostConsumptionTests.nativePowerIntegrityThroughAPIAndBuiltCLI`
executes the existing power-integrity factory through the public runtime and the
built `xcircuite-flow run` command in separate workspaces. The test generates its
four lower fixtures from the synthetic sheet law. Both paths consume copies that
preserve exact input bytes, content identities and numerical settings; only run
identity and local availability root are bound to the Host. Independent
sheet-resistance/current-density laws distinguish the two route widths. Unknown
corner and numerical overflow remain blocked/failed, and each path reloads the
attested ledger, retained request, run result and axis artifacts. The command is
the product built beside the test bundle. `LSI_ELECTRICAL_HOST_OUTPUT_ROOT`
optionally retains the generated inputs and both workspaces. This is
synthetic characterization consumption, not process qualification or release.

### Test compilation ownership

[PDKIdentityHandoffTests](Tests/PDKIdentityHandoffTests/DESIGN.md) independently
verifies native PDK stage provenance, physical replacement admission and database
source identity composition. It does not compile the broad XcircuiteTests target.

```text
XcircuiteDatabaseProvidersTests -> XcircuiteDatabaseProviders + database public API
PhysicalInverterCharacterizationTests -> PhysicalInverterCharacterizationSupport
                                     -> CoreSpice + CoreSpiceIO + TimingCore
PhysicalInverterCharacterizationSupport -> CoreSpice + CoreSpiceIO
                                       -> PhysicalInverterTestSupport -> layout public API
XcircuiteTests -> Xcircuite + CLI support + PhysicalInverterTestSupport
```

Each isolated test product compiles only its transitive target dependencies.
Selected execution filters choose behavior within the selected product; they do
not establish compilation isolation. On the verified Apple Swift 6.4 release
with its default `swiftbuild` engine, focused preparation uses `swift build
--product <test-target>` and execution uses `swift test --test-product
<test-target> --skip-build --filter <suite>`. `--build-tests` owns package-wide preparation and must not be used to
prove focused compilation. The selected build plan and actual test events prove
these boundaries. Original behavioral assertions remain in their test modules;
the master and characterization fixtures each have one regular test-only support
owner.

## Qualification Fixture Retention

[Qualification record integration tests](Tests/XcircuiteTests/XcircuiteQualificationRecordIntegrationTests.swift)
verify independent model-free primary/oracle original outputs, phase bindings
and actual retained-record refusal. [DFT executor tests](Tests/XcircuiteTests/DFTFlowStageExecutorTests.swift)
exercise the strict process-evidence builder through the host's direct typed
stage; [timing scope fixtures](Tests/ReleaseTimingScopeAdmissionTests/ReleaseTimingScopeFixture.swift)
preserve both original outputs in their build request inventories. No requested
model IDs become completed receipts. Canonical schema and model-coverage authority
remain in [ToolQualification](../../Foundation/ToolQualification/DESIGN.md); these fixtures
establish native CPU consumer boundaries, not physical qualification.

## SPICE Passive Source Patch Contract

The exported numeric parameter patcher preserves CoreSpice `passiveModelCandidate`
when reconstructing a component after editing another field. A numeric patch to
the candidate's provisional primary `r/c` value is ambiguous: it could erase a
model reference or replace a parameter value. The patcher returns a typed source
role refusal rather than guessing. Explicit primary values and resolved model
references retain their existing patch behavior. Tests patch a secondary C field,
serialize/reparse the result and verify the bare role survives; primary-candidate
patches fail explicitly. This contract consumes
[ParsedIR passive source roles](../../Products/CoreSpice/Sources/CoreSpiceParsedIR/DESIGN.md#passive-source-candidate-contract)
and does not introduce numerical capacitor model support.

Current logic execution uses [ActualCellStages](Sources/Xcircuite/ActualCellStages/DESIGN.md). Legacy structural comparison is not functional release evidence.
