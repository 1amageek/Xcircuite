# Physical Inverter Electrical Flow Tests

## Purpose and Scope

This isolated test target owns the original sample-process INV composition from full-mask GDS through native PEX, genuine SPEF, and public native STA. The parent is [Xcircuite](../../DESIGN.md). It has no children. Evidence is explicitly nonproduction analytical evidence, never foundry qualification or distributed RC timing.

## Responsibilities and Boundaries

The target assembles public inputs and verifies their actual retained results. The generated master geometry, original SPICE, four ports, and characterization equations remain owned by their shared support targets. A lower generator correction selects a new baseline; the six generated inputs are immutable after their content digests are recorded in each run. Earlier invalid baselines remain separate failure evidence. The [electrical support target](../PhysicalInverterElectricalTestSupport/DESIGN.md) owns the single analytical electrical-law definition; this target owns its content-addressed calibration artifact. It neither fits that law to Liberty nor alters coefficients when a measured axis refuses an operating point.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | isolated test target | Host composition owner | Package graph and execution belong to the parent |
| [Master support](../PhysicalInverterTestSupport/DESIGN.md) | depends on | rule-admitted master writer and per-run digests | Single generated full-mask fixture | Consume the current lower generator; preserve generated inputs and SPICE throughout each run |
| [Characterization support](../PhysicalInverterCharacterizationSupport/DESIGN.md) | depends on | actual bounded characterization and retained integrity | Single measured Liberty owner | Source revision is mandatory; analytical scope remains explicit |
| [Electrical support](../PhysicalInverterElectricalTestSupport/DESIGN.md) | depends on | single fixed analytical law and technology construction | Shared law owner | Preserve coefficients, encoded meaning and calibration purpose |
| [PEX native](../../../../Products/PEXEngine/Sources/PEXNative/DESIGN.md) | depends on | configuration v3, device-aware capture and calculation | Four-material extraction | Complete conductive/cut inventory and exposed electrode faces are required |
| [Native input preparation](../../../../Products/PEXEngine/Sources/PEXNative/InputPreparation/DESIGN.md) | depends on | Explicit supplemental net selectors and snapshot-local resolved bindings | Configuration owns the four supplemental net identities | Inspect resolved bindings against their actual prepared snapshot |
| [Timing core](../../../../Products/TimingEngine/Sources/TimingCore/DESIGN.md) | depends on | SPEF parsing, equipotential reduction and checked characterization | Source operators and finite-grid admission | Same-net C contributes zero only at the explicit lumped boundary |
| [STA](../../../../Products/TimingEngine/Sources/STAEngine/DESIGN.md) | depends on | native STA result and reduction evidence | Actual cap-load propagation | No distributed finite-resistance dynamics are claimed |

## Architecture

```mermaid
flowchart LR
  Master[Shared original INV] --> GDS[Immutable per-run full-mask GDS]
  Master --> Spice[Original four-port SPICE]
  Master --> Characterize[Shared actual CoreSpice characterization]
  Characterize --> Liberty[Retained INV.lib]
  Law[Explicit sample law plus calibration identity] --> PEX[Public production PEX executor]
  GDS --> PEX
  Spice --> PEX
  PEX --> IR[Four-net distributed ParasiticIR]
  PEX --> Raw[Raw genuine SPEF]
  Raw --> Canonical[Existing canonical artifact: identical bytes]
  IR --> Terminals[PEX canonical terminal output]
  Terminals --> STA[Public native STA executor]
  Liberty --> STA
  PDK[Exact sample-process PDK and constraints] --> STA
  STA --> Evidence[Effective load, checked tables and gates]
```

## Contracts and Invariants

- Configuration v3 declares ACTIVE, POLY, M1, M2, CONTACT and VIA1, selects `deviceAwareMOS`, and adds only original port rectangles as supplemental pins. Supplemental selectors explicitly name the root INV occurrence and the configuration-owned pin net UUIDs. Preparation resolves those selectors against the actual capture; the verifier compares snapshot-local resolved bindings with the same supplemental identities. Exposed faces and deterministic pin indices remain unchanged.
- Imported GDS retains its original 1000 DBU per micrometer source units and geometry. The fixture annotates a value copy with the same four supplemental pins and obtains integer coordinate provenance from the public device-owned capture. `snapshot.coordinateUnits` owns footprint, electrode-face and mesh-span coordinates; `snapshot.hierarchy.units` remains the original source units. Public `DatabaseUnitScale` conversion with finite/range and physical round-trip admission represents the original four exposed M1 faces and the fixed 0.2 micrometer mesh span in that captured scale without a guessed scale multiplier. Capture has four components and four pins, no opens/shorts, and preserves raw shapes; device extraction has two MOS with distinct source and drain.
- Every conductor, material-sensitive cut alternative and unordered coupling pair has explicit positive coefficients, ranges and SI units. Calibration identifies that law definition and original master; it is neither empirical calibration nor production process data.
- Runtime PEX preserves the calibration identity, configuration and execution artifacts. Require all four source and extracted ports, including vss, matched without unresolved terminals or source warnings.
- Genuine SPEF and the existing canonical consumer view have identical content identities and bytes. The separate, explicitly selected STA view uses the PEX canonical terminal profile. Parse both views and compare all scoped terminals, node names, operator types, endpoint pairs, multiplicities and values against the same IR. Distributed same-net capacitor operators and positive inter-net operators remain present. Only the public equipotential reducer collapses same-net operators, with retained policy and limitation evidence.
- TOP/U1/INV timing uses the same four nets and actual INV.lib. External output load is 50 fF. Input slew is inside the common intersection of all measured tables. Effective output load must remain inside every measured load axis; no extrapolation, adaptive law adjustment or manual SPEF editing is permitted. The measured Liberty signal pins in and out define U1 timing connections. Power and ground remain pg_pin entries, physical connections and top-level nets. The explicit 16 MiB STA ceiling matches the candidate suite and covers the measured 3,883,316-byte original SPEF. No default is changed.
- A passed STA gate requires completed actual native STA, no violations, exact PDK/Liberty identities, checked positive delay and slew, and explicit cap-load reduction evidence.
- Verification reads consumed request inputs through the exact availability bindings returned in `STAExecutionResult.inputBindings`, requiring one binding for the requested reference and rechecking its bytes with the public `FileSystemTimingArtifactReader` rooted at the exact workspace. A content-only `ArtifactReference` does not register caller inputs in the workspace artifact catalogue. Published stage outputs are read through their retained stage bindings.

## Runtime Flows

Each method owns a unique workspace. The success method writes the shared master, performs actual shared characterization, records typed PEX and timing inputs, runs public PEX then public STA, and reads digest-verified retained stage artifacts. Integrity refusal alters only calibration bytes after its identity is frozen. Grid refusal selects an out-of-grid timing load and requires explicit refusal rather than extrapolation.

Input slew uses the lower owner's standard SDC contract: flags-free `set_input_transition <finite positive value> [all_inputs]`, in the native parser's default nanosecond units, seeds the existing default input slew. Actual per-net propagation preserves internally computed slews. Subsets, polarity/scenario flags and ambiguous targets are unsupported and cannot be rounded into a global default. The fixture records the measured common-axis midpoint in a genuine `.constraint/.sdc` input and uses the default native engine. The parent must first verify the lower implementation before executing this composition.

## State, Ownership, and Lifecycle

No suite-wide mutable cache or static workspace is used. `LSI_ELECTRICAL_FLOW_OUTPUT_ROOT`, when provided by the runner, retains uniquely named complete workspaces for audit; otherwise the test owns a temporary directory and explicit cleanup. `LSI_CHARACTERIZATION_CORESPICE_REVISION` identifies the actual selected solver source. Runtime/store owns stage persistence and the fixture owns only initial input files.

## Failure, Concurrency, and Constraints

Input mutation, electrode/capture mismatch, law-domain refusal, nonpositive values, calibration mismatch, source loss, grid refusal and failed gates remain failures. Existing lower bounded capture/calculation/projection and characterization budgets are used. Methods have a two-minute Swift Testing limit and the parent runner supplies process timeout. No shared mutable state is introduced.

## Verification and Change Impact

`actualFullMaskPEXToPublicSTA` owns the complete successful composition and operator/load correspondence. `rejectsAlteredCalibrationInput` owns actual production capture refusal before PEX result publication. `rejectsOperatingPointOutsideMeasuredGrid` owns public checked-characterization refusal of the actual measured library. Changes to the shared master, characterization, PEX input/export, host artifact views, Timing reduction, or STA load/axis contracts require these focused methods. Build, runtime execution, package integration and commit evidence remain parent-owned and are required before completion.
