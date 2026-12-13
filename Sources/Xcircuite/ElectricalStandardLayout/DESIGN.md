# Electrical Standard Layout

## Purpose and Scope

Own standard-layout electrical preparation and lossless projection of admitted
route geometry into `PhysicalDesignSnapshot`. Parent: [Xcircuite module](../DESIGN.md).
No children. Algorithms and material characterization belong to domain engines.

## Responsibilities and Boundaries

The builder consumes caller-owned actual `LayoutDocument` geometry. The stage
owns source resolution, technology/layer mapping admission and retained input
bindings. The stage owns the producer of every generated output; upstream
producer identities remain attached to their unchanged input bindings. A minimum
design rule is not authority for an unknown conductor width.
The electrical engine owns topology, resistance, current and electrical findings.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Module](../DESIGN.md) | parent | Exact source identity and flow failure | Host composition | Successful preparation is not process qualification |
| [Layout path geometry](../../../../../Products/semiconductor-layout/Sources/LayoutCore/PathGeometry/DESIGN.md) | depends on | Actual path width and endpoint cap | Geometry authority | Cap styles are part of the footprint |
| [Layout I/O](../../../../../Products/semiconductor-layout/Sources/LayoutIO/DESIGN.md) | depends on | Standard source conversion | Document decoding | A default DEF width must match source LEF preferred WIDTH |
| [Conductor capture](../../../../../Products/semiconductor-layout/Sources/LayoutVerify/ConductorCapture/DESIGN.md) | depends on | Captured integer pin bands, coordinate units and actual contact incidence | Pin access geometry authority | Raw hierarchy geometry is not the captured integer geometry |
| [DEF](../../../../../Foundation/swift-mask-data/Sources/DEF/DESIGN.md) | depends on | Default and explicit routing-point extensions | Standard geometry | The normal-wire IR width placeholder is not process width |
| [Physical routing](../../../../../Products/PhysicalDesignEngine/Sources/PhysicalDesignCore/RoutingGeometry/DESIGN.md) | depends on | Known per-segment width and square-ended native conductors | Canonical geometry | Nil width remains unknown; canonical JSON is resume authority |
| [Electrical core](../../../../../Products/ElectricalSignoffEngine/DESIGN.md) | used by | Actual route width, units and explicit material profile | Native signoff input | Measured PEX resistance and sheet resistance have distinct authority |

## Architecture

```text
Exact standard source + source technology + explicit layer map + selected cell LEF
    -> actual route geometry and source-bound ports
    -> unique existing terminal endpoint / positive port contact
    -> width/cap/grid and pin identity admission
    -> canonical physical snapshot + verified input manifest
    -> native topology -> retained signoff result -> gate / ledger / resume
```

## Contracts and Invariants

- Units must be positive, exactly representable integer DBU per micrometer.
  Width and routed coordinates must lie on that database grid. An integer DBU
  candidate is admitted only when dividing it by the scale reconstructs the
  original micrometer Double exactly. Standard decoders generate coordinates by
  that same division; sub-grid caller values are rejected rather than rounded.
  Cell placement frames admit original source dimensions and pose coordinates
  before arithmetic. Explicit LEF SIZE is the primary frame authority. Without
  LEF SIZE, source rectangles (origin and dimensions) and polygon vertices define
  the frame; their integer bounds are combined without floating-point unions.
  A no-LEF PATH frame is outside this bounded profile and fails explicitly rather
  than using an approximate or privately reconstructed footprint.
  The builder uses the public DEF orientation admission contract: exactly eight
  orthogonal orientations and unit magnification. Rotation is reduced modulo
  360 before adding the mirror-X 180-degree adjustment, so large finite equivalent
  angles cannot erase the adjustment through floating-point addition. The reduced
  source rotation and magnification must themselves pass the public DEF admission
  before the adjustment; a near-orthogonal source angle cannot become supported
  because addition erases its difference. No guessed finite-angle ceiling is
  imposed. It transforms admitted frame
  corners with checked Int64 reflection, quarter turns and translation, then
  computes positive extents by checked integer subtraction. Original instance
  translation and repetition steps are independently admitted; row-major array
  offsets use checked integer multiplication and addition, preserving occurrence
  ordinals and IDs; returned cells retain the existing ID sort. Off-grid source values, unsupported transforms and arithmetic
  overflow fail before a successful snapshot. Derived floating-point corner,
  union, translation or extent values are never re-admitted as source coordinates.
- Every admitted route segment retains its actual positive even `widthDBU`.
  Source-free geometry and a profile/configuration width cannot supply a missing
  width. The builder does not infer process width from a technology rule.
- The supported path profile is independent nondegenerate rectilinear segments with
  explicit flat signed endpoint extensions, including flush and half-width caps.
  Round caps and arbitrary polygons fail explicitly until a lossless projection exists.
- A rectangular conductor uses its minor dimension as width and insets both
  centerline endpoints by half the width. Reconstructed square caps must recover
  the complete original rectangle, including both endpoint areas. Cap extents
  and complete footprint spans must remain representable in integer DBU.
- Named fixed vias retain their definition ID, position, net and connection
  layers. Transformed contacts that cannot be represented by the canonical via
  model are unsupported, rather than flattened to a different footprint.
- `standardCellLibraryInput` is an explicit retained LEF binding. All inputs are
  decoded from bytes read by the existing workspace bounded, digest-verified
  artifact reader. Purpose bindings may reuse exact content without storage copies.
  DEF, selected cell LEF, technology and mapping remain manifest authority.
  Purpose aliases change only logical IDs; content reference, descriptor,
  availability and producer remain intact. `sourcePinAccessInputIdentities` and
  `sourcePinAccessInputManifestLogicalID` link pin-access records to these inputs.
  Injected technology has one caller-owned authority and cannot compete with a
  simultaneously retained technology source.
- Layout I/O owns connected DEF master/pin/pose/net resolution against selected LEF.
  The declared connectivity DEF, when present, owns the electrical component and
  pin identities. Its supported single-rectangle port profile and explicit direction are required;
  missing/ambiguous source bindings fail atomically. Macro SIZE is placement-frame
  authority, never a fabricated conductor or empty-master bounding box.
- Electrical access requires exactly one existing root wire terminal endpoint on
  the declared net, inside the transformed actual port rectangle, with public
  native positive pin incidence and the same actual electrical component as its
  source wire. Declared via pad/cut/landing contacts may establish that component;
  conflicting net claims or captured shorts reject admission. A terminal has degree one in the same-net
  source wire endpoint graph on its layer. The source port layer remains access-layer authority; the contacted wire layer
  and incident via/master references are retained separately. Source shape/endpoint ordinal, exact
  instance/master/pin, normalized pose, port rectangle and net are retained as
  snapshot metadata. Each `sourcePinAccess` record retains `capturedPort` with
  integer `minX`, `minY`, `maxX`, `maxY` and `unitsPerMicron` from the same captured
  pin band. Its existing `port` rectangle is a micrometer display projection of
  those integer bounds, not numerical admission authority. Existing endpoint,
  source wire, layer and via identity fields retain their meaning.
  Centers, nearest points and fabricated endpoints are not
  access authority. Zero/multiple supported endpoints block preparation.
  The host admits exactly one positive-area captured pin band. It never unions
  bands or uses an arbitrary polygon envelope. Public native capture owns source
  pin admission and checked integer orthogonal transformation; transformed raw
  hierarchy Double polygons do not supply bounds for endpoint selection.
  Document and capture DBU scales must be positive exactly representable Int64
  integers, with the capture scale an integer multiple of the document scale.
  Existing source endpoint coordinates are multiplied by that ratio with checked
  Int64 arithmetic and compared inclusively with the captured bounds. Overflow
  or an inexact scale relationship fails explicitly. Captured half-grid bounds
  remain on the capture lattice rather than being rounded back to document DBU;
  endpoint coordinates in the returned snapshot remain the original source DBU.
- Direct component pins retain exact DEF instance name as `cellID` and exact pin
  name. Arrays/nested occurrences lack proven canonical identity mapping and are
  typed unsupported. Source direction is preserved; role cannot supply direction.
- Source route/contact footprint comparison excludes the newly imported real LEF
  pin-metal surfaces. Their exact port geometry and positive incidence are checked
  separately; pin metal does not change retained source wire width. Comparisons
  convert captured bands through their public coordinate units onto one exact
  common integer lattice. Native signoff must preserve the distinct positive
  source wire endpoints through the lower topology extractor contract; merging
  them into self edges cannot establish the independent resistance/IR oracle.
- Original source references and descriptors survive input-manifest retention.
  Domain execution and retained results use the verified canonical snapshot;
  standard interchange does not replace the routing engine's resume authority.
- Default normal DEF wires require an actual bound LEF source with positive
  preferred WIDTH. The adopted Layout decoder uses MINWIDTH when present; decoded
  default width must equal preferred WIDTH or preparation is typed unsupported.
  Injected/JSON technology rules cannot prove the omitted source width. This
  profile proves generated native normal-net interchange, not general DEF support.
- The host composes verified Layout batch/live contracts with the verified DEF
  endpoint converter through an explicit, consistent exact dependency graph.
  Actual standard decoding and conductor/contact footprint tests establish the
  used boundary. Pending Layout device/DRC paths do not inherit qualification from
  this route geometry proof.

- `standardCellLibraryMaskInput` is an optional explicit GDSII layout binding.
  It requires selected cell LEF, primary layout DEF and no separate connectivity
  input, and retained technology rather than an injected unreferenced value. A GDS primary source paired with DEF cannot establish full-body equality. The stage reads and verifies the
  original mask bytes through the same bounded reader, decodes the full IRLibrary,
  and passes it to Layout I/O; processAssets remains LEF-only. The retained input
  manifest preserves the mask content reference, purpose and producer. No
  candidate-after mask substitution or abstract-master fallback is admitted.
- Full-mask geometry admission belongs to Layout I/O: selected master identity,
  common DBU, technology layer pairs, body bounds, zero LEF origin, transitive
  closure and exact single-RECT source PORT matching are checked there. This host
  does not repair units, invent port metal or duplicate pose normalization.

- Each invocation publishes one component-owned producer identity with kind
  `engine`, the configured `toolID`, and implementation version `1.0.0` on every
  generated snapshot, input manifest, derived GDS and derivation artifact. Build
  is absent because this contract does not measure an executable image. This
  implementation identity is separate from the conversion policy and process
  qualification. No producer is copied from an upstream artifact.
- `ElectricalStandardLayoutDerivation.output` equals the complete returned GDS
  binding, including its producer. The derivation retains the actual run/stage
  and exact input bindings; workspace persistence verifies generated content.
  Downstream input-purpose conversion preserves content identity and producer.
  LVS rejects a generated output without producer before performing comparison.
- Derived GDS uses `MaskDataFormatConverter.exportDocument` and its lower-owned
  geometry exchange profile. The host does not copy the private projection or
  strip properties. Original DEF and master bindings remain in the input
  manifest; raw source properties remain subject to the converter's refusal.
  A fresh private temporary directory owns export, bounded maximum-plus-one
  reading, file close and directory removal. All cleanup completes before
  publication. Cancellation and conversion/read/cleanup failures fail the
  stage; cleanup diagnostics retain any preceding failure.

## Runtime Flows

Resolve source and technology -> decode -> admit width/cap/grid -> persist the
complete snapshot and input manifest -> return preparation gate. The native
electrical service verifies bound inputs before extracting topology, and the
signoff executor retains its actual result and artifact-integrity gate.

## State, Ownership, and Lifecycle

Builder and stage configuration are Sendable values. Projection arrays and
lookup tables are invocation-local. Workspace infrastructure owns materialized
inputs, persistence and run lifetime. No shared mutable state is introduced.
Private cell-frame point/bounds helpers own only invocation-local integer values;
their mutation and checked arithmetic do not escape the builder call. Native,
WASM and Embedded share this same value ownership, with no conditional storage
or synchronization implementation.

## Failure, Concurrency, and Constraints

Unsupported geometry, unknown source dimensions and invalid numeric conversion
are typed import failures and block preparation without successful artifacts.
Lower standard conversion failures retain their concrete reason in the failed
preparation diagnostic. Cancellation remains flow cancellation; native task cancellation propagates as
`CancellationError`. Unqualified canonical physical width
remains a typed electrical failure and cannot become a passing signoff gate.
Wire endpoint indexing is linear in admitted source segments. Candidate work uses
caller conductor capture limits and a checked aggregate probe budget; exhaustion
is typed unavailable. Projection work is linear in admitted shapes and path points; no large-design
performance or process qualification is claimed.

## Verification and Change Impact

Standard route projection retains the original ordered path endpoints and maps
`LayoutPath.flatEndpointExtensions()` into explicit PhysicalCore DBU extensions.
The PhysicalCore qualified footprint validates the projected conductor; the host
does not replace flush caps with half-width caps or move endpoints. Rectangular
analysis inputs retain the existing exact constant-width decomposition.

DEF net class, absent or explicit USE, route status and special route SHAPE are
projected from the retained standard metadata into their typed PhysicalCore
values. Unsupported source attributes and conflicting route/net declarations
fail before snapshot publication. The original full-mask fixture retains four
SPECIALNETS with zero extensions, width 200 and no inferred USE. Root-port and
master-body preservation are independently owned by LayoutIO.

[ElectricalStandardLayoutImportTests](../../../Tests/XcircuiteTests/ElectricalStandardLayoutImportTests.swift)
owns stage input bindings, normal-output producer persistence and blocked preparation.
[ElectricalStandardPinAccessTests](../../../Tests/XcircuiteTests/ElectricalStandardPinAccessTests.swift)
owns source endpoint selection and missing/multiple/conflicting/direction refusal.
Its typed admission failures, cancellation and the existing contact-probe budget
remain required.
[ElectricalStandardPinGridTests](../../../Tests/XcircuiteTests/ElectricalStandardPinGridTests.swift)
owns the canonical FN boundary regression and actual source-bound DEF/LEF import
under all eight standard orientations. The canonical regression must exercise
source x400..800/y2000..2400 under FN translation 12200/10000 DBU: its world
source-grid x bounds are 11400..11800, and the existing endpoint at x11800 must
remain admitted even though the derived Double maximum is
11.799999999999999 micrometers. Actual DEF cases must retain the original source
placement, instance/master/pin/net identity and exact existing boundary endpoint
through the public converter and builder for each orientation.
The retained integer bounds and capture scale must agree with public capture;
source endpoint/ordinal and contact identity must remain unchanged. These are
focused completion conditions, not a claim of runtime success.
[ElectricalRouteWidthTests](../../../Tests/XcircuiteTests/ElectricalRouteWidthTests.swift)
owns actual native standard-footprint composition and width-dependent signoff.
Actual native routing retained JSON/DEF must be decoded through this component
and reproduce per-segment width, square-cap footprint and named contact identity.
The final composition fixture compares the native pad/cut regions and actual
contact edges of the decoded DEF against geometry reconstructed from the original
retained native routing result. Region equality alone cannot establish contact
identity. The source-bound normal-wire LEF width, omitted default extensions and
standalone named vias are consumed through the public standard decoder; no
endpoint or via footprint is fabricated at the host boundary.
Independent synthetic sheet-law fixtures declare a canonical load cell and pin
ownership, then use the actual projected route width and endpoints to compare
R/IR/current density through native topology, host result artifacts and ledger
provenance. This does not qualify hierarchical device-pin extraction.
Unknown width, unsupported cap/polygon and numeric grid/range failures must remain
observable. Changes to source conversion or material semantics require rechecking
this boundary and its direct electrical consumers.

[ElectricalStandardCellFrameTests](../../../Tests/XcircuiteTests/ElectricalStandardCellFrameTests.swift)
owns canonical builder eight-pose projection and source-admission failures.
Cell-frame regression evidence must exercise the public builder with the actual
LEF frame width 1.8 micrometers and DEF translation 10.4 micrometers at 1000 DBU
per micrometer: the maximum x is the integer 12200, independent of floating-point
addition. Tests also cover all eight orientations, row-major repetition, no-LEF
rectangle/polygon frames and explicit off-grid/overflow/unsupported refusals.
This frame profile intentionally excludes no-LEF PATH masters; their prior
floating-point envelope does not establish canonical placement dimensions.
Eight-orientation and repetition checks establish the builder's admitted canonical
LayoutDocument boundary. Original DEF/LEF numeric admission, integer SIZE-based
pose normalization and inverse export are owned by
[Layout I/O](../../../../../Products/semiconductor-layout/Sources/LayoutIO/DESIGN.md).
The separate PinGrid tests must check adoption of that source normalization
contract through actual eight-orientation standard import; canonical CellFrame
tests do not replace that evidence. The B7 same-candidate lifecycle fixture remains
specifically an N-pose composition fixture.

The actual native DEF fixture binds the selected standard-cell LEF used by native
routing, checks source access endpoints and scoped identities, and executes native
electrical signoff with explicit sheet material/load rules. Retained topology,
R/J/IR, exact inputs, preparation/signoff artifacts and ledger prove this bounded
composition. Missing LEF, pin binding, direction or unique access produces no
successful snapshot. General macro ports and via resistance remain unqualified.

Full-mask preparation tests use a candidate-before generated inverter source view
with matching LEF/logic/SPICE, preserve device body and labels, and check actual
public preparation. Missing, unused/ambiguous, wrong-kind/format, digest-tampered,
unit-mismatched and nonmatching PORT inputs produce no successful snapshot. This
fixture is explicit sample-process development evidence, not qualification.

When full mask preparation is requested, the stage additionally retains a standard
GDS output generated from the composed LayoutDocument, and typed derivation
lineage naming exact DEF, mask, LEF and technology bindings plus that output.
The canonical electrical snapshot is not a mask-body encoding. Tools declare and
consume the retained GDS reference; lineage is separate owner evidence.

The caller supplies `derivedGDSByteLimit` with the full-mask input. The limit is a
publication/retained-byte ceiling, checked before publishing any successful
snapshot, GDS or lineage. Unused budgets and missing full-mask budgets are typed
configuration failures. Encoding uses the same public export composition as
MaskDataFormatConverter's GDS branch: IRLayoutConverter.exportLibrary with the
original technology and no DEF metadata, then GDSLibraryWriter.write. The GDS
branch does not augment export technology. Input/source/hierarchy admission is
separate from this output limit; the existing writer provides no peak-allocation
limit, so the output ceiling is not an allocator guarantee.

The validated full-mask specification advertises JSON and GDSII outputs; other
standard preparation specifications advertise JSON only. Capability declarations
follow the actual optional output contract and do not change trust qualification.

[PhysicalCandidateFeedbackTests](../../../Tests/XcircuiteTests/PhysicalCandidateFeedbackTests.swift)
checks all four full-mask outputs, complete derivation/output equality, original
source preservation and the actual LVS input-purpose binding. The existing
missing-output-producer refusal remains owned by
[SignoffFlowStageExecutorTests](../../../Tests/XcircuiteTests/SignoffFlowStageExecutorTests.swift).
Producer changes require these focused writer tests and the candidate flow to
recheck their direct assumptions; geometry and qualification authorities remain
with their existing owners.
