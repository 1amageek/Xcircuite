# Electrical Standard Layout

## Purpose and Scope

Own standard-layout electrical preparation and lossless projection of admitted
route geometry into `PhysicalDesignSnapshot`. Parent: [Xcircuite module](../DESIGN.md).
No children. Algorithms and material characterization belong to domain engines.

## Responsibilities and Boundaries

The builder consumes caller-owned actual `LayoutDocument` geometry. The stage
owns source resolution, technology/layer mapping admission and retained input
bindings. A minimum design rule is not authority for an unknown conductor width.
The electrical engine owns topology, resistance, current and electrical findings.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Module](../DESIGN.md) | parent | Exact source identity and flow failure | Host composition | Successful preparation is not process qualification |
| [Layout path geometry](../../../../semiconductor-layout/Sources/LayoutCore/PathGeometry/DESIGN.md) | depends on | Actual path width and endpoint cap | Geometry authority | Cap styles are part of the footprint |
| [Layout I/O](../../../../semiconductor-layout/Sources/LayoutIO/DESIGN.md) | depends on | Standard source conversion | Document decoding | A default DEF width must match source LEF preferred WIDTH |
| [DEF](../../../../swift-mask-data/Sources/DEF/DESIGN.md) | depends on | Default and explicit routing-point extensions | Standard geometry | The normal-wire IR width placeholder is not process width |
| [Physical routing](../../../../PhysicalDesignEngine/Sources/PhysicalDesignCore/RoutingGeometry/DESIGN.md) | depends on | Known per-segment width and square-ended native conductors | Canonical geometry | Nil width remains unknown; canonical JSON is resume authority |
| [Electrical core](../../../../ElectricalSignoffEngine/DESIGN.md) | used by | Actual route width, units and explicit material profile | Native signoff input | Measured PEX resistance and sheet resistance have distinct authority |

## Architecture

```text
Exact standard source + source technology + explicit layer map
    -> decoded actual route geometry -> width/cap/grid admission
    -> canonical physical snapshot + verified input manifest
    -> native topology -> retained signoff result -> gate / ledger / resume
```

## Contracts and Invariants

- Units must be positive, exactly representable integer DBU per micrometer.
  Width and routed coordinates must lie on that database grid. An integer DBU
  candidate is admitted only when dividing it by the scale reconstructs the
  original micrometer Double exactly. Standard decoders generate coordinates by
  that same division; sub-grid caller values are rejected rather than rounded.
- Every admitted route segment retains its actual positive even `widthDBU`.
  Source-free geometry and a profile/configuration width cannot supply a missing
  width. The builder does not infer process width from a technology rule.
- The supported path profile is independent nondegenerate rectilinear segments with
  half-width square endpoint extension. Other cap styles and arbitrary polygons
  fail explicitly until a lossless projection exists.
- A rectangular conductor uses its minor dimension as width and insets both
  centerline endpoints by half the width. Reconstructed square caps must recover
  the complete original rectangle, including both endpoint areas. Cap extents
  and complete footprint spans must remain representable in integer DBU.
- Named fixed vias retain their definition ID, position, net and connection
  layers. Transformed contacts that cannot be represented by the canonical via
  model are unsupported, rather than flattened to a different footprint.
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

## Runtime Flows

Resolve source and technology -> decode -> admit width/cap/grid -> persist the
complete snapshot and input manifest -> return preparation gate. The native
electrical service verifies bound inputs before extracting topology, and the
signoff executor retains its actual result and artifact-integrity gate.

## State, Ownership, and Lifecycle

Builder and stage configuration are Sendable values. Projection arrays and
lookup tables are invocation-local. Workspace infrastructure owns materialized
inputs, persistence and run lifetime. No shared mutable state is introduced.

## Failure, Concurrency, and Constraints

Unsupported geometry, unknown source dimensions and invalid numeric conversion
are typed import failures and block preparation without successful artifacts.
Lower standard conversion failures retain their concrete reason in the failed
preparation diagnostic. Cancellation remains flow cancellation. Unqualified canonical physical width
remains a typed electrical failure and cannot become a passing signoff gate.
Projection work is linear in admitted shapes and path points; no large-design
performance or process qualification is claimed.

## Verification and Change Impact

[ElectricalStandardLayoutImportTests](../../../Tests/XcircuiteTests/ElectricalStandardLayoutImportTests.swift)
owns stage input bindings and blocked preparation.
[ElectricalRouteWidthTests](../../../Tests/XcircuiteTests/ElectricalRouteWidthTests.swift)
owns actual native standard-footprint composition and width-dependent signoff.
Actual native routing retained JSON/DEF must be decoded through this component
and reproduce per-segment width, square-cap footprint and named contact identity.
Independent synthetic sheet-law fixtures declare a canonical load cell and pin
ownership, then use the actual projected route width and endpoints to compare
R/IR/current density through native topology, host result artifacts and ledger
provenance. This does not qualify hierarchical device-pin extraction.
Unknown width, unsupported cap/polygon and numeric grid/range failures must remain
observable. Changes to source conversion or material semantics require rechecking
this boundary and its direct electrical consumers.
