# Physical Inverter Test Support

## Purpose and Scope

Parent: [Xcircuite package](../../DESIGN.md). This regular, test-only support
module owns the single sample-process inverter baseline generator. It has
no children and is not a package product.

## Responsibilities and Boundaries

`PhysicalInverterMasterFixture` generates matching baseline GDS, LEF, SPICE, RTL
and technology inputs. Its package-visible read-only properties and `write(to:)`
are the sibling test contract. All generation helpers remain private. It owns
no characterization equations, host runtime or production behavior.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Test compilation ownership | Single support owner | No production dependency |
| [Characterization](../PhysicalInverterCharacterizationSupport/DESIGN.md) | used by | Master files and digests | Same-master timing evidence | Preserve generated baseline bytes within each run |
| [Electrical composition](../PhysicalInverterElectricalFlowTests/DESIGN.md) | used by | Master geometry, technology and digests | Rule-admitted bridges and full-mask capture | Recharacterize a changed baseline identity |
| [Host](../../Sources/Xcircuite/DESIGN.md) | coordinates with | Physical candidate feedback tests | Native LVS/full-mask evidence | No host implementation dependency |
| [Layout](../../../../Products/semiconductor-layout/DESIGN.md) | depends on | LayoutAutoGen/Core/IO/Tech | Actual geometry and standard export | No replacement fixture |

## Architecture

```text
layout public API + selected M1 rule/grid -> single master writer -> immutable baseline value + files
                       -> characterization tests / host feedback tests
```

## Contracts and Invariants

Sibling consumers use the same writer, properties and file digest map. Bridge
geometry is fixture-owned connectivity between actual generated MOS terminals.
Its half-width is the smallest positive multiple of the selected technology grid
whose doubled physical width meets the selected M1 minimum-width rule. Grid and
minimum width are admitted through the technology's `DatabaseUnitScale`; bridge
coordinates must be exactly representable on that grid and in standard mask
integer coordinates. Missing, nonfinite, nonpositive or unrepresentable rule/grid
values fail generation instead of selecting an arbitrary width.

`exactSourceRectangle(for:)` is a package-visible geometric view for sibling
verification of original shapes. It accepts finite positive rectangles and
polygons with exactly four distinct rectangle corners after removing one optional
closing point, requiring every adjacent edge to be axis parallel. It rejects
other geometry and nonrectangular polygons with a typed fixture error. The view
does not replace source geometry or admit an arbitrary polygon's bounding box;
GDS import may preserve the same rectangular boundary as `.polygon`.

The generator preserves two MOS, their SPICE W/L, and the four named ports.
Cell size and port surfaces are derived from the generated body. A generation
change establishes a new baseline; every consumer preserves that run's generated
GDS, LEF, SPICE, RTL and technology bytes against its returned digest map. Existing
200-DBU interchange cases retain their own import-congruence contract and do not
qualify the new baseline's DRC. Characterization and electrical-law calibration
must bind the new baseline digests without changing their equations or coefficients.

## State, Ownership, and Lifecycle

Each caller owns a unique temporary or retained root and its cleanup. Returned
values are Sendable; this module adds no shared state or mutable cache.

## Failure, Concurrency, and Constraints

Generation and I/O failures propagate by throws. Sibling callers retain existing
isolation and byte/work limits; this module does not introduce a fallback.

## Verification and Change Impact

[Characterization tests](../PhysicalInverterCharacterizationTests/PhysicalInverterCharacterizationTests.swift)
prove original master/table correspondence and typed failure.
[Physical candidate feedback](../XcircuiteTests/PhysicalCandidateFeedbackTests.swift)
proves actual native LVS, imported baseline M1 minimum width/grid/integer
coordinates, run-local digest preservation, and parameterized full-mask import. Changing the support
contract requires both consumers to compile and their affected behavior to run.
The baseline LVS method owns bridge admission evidence independently of the
electrical flow. The electrical capture verifier checks that the admitted source
geometry and run-local file digests survive public PEX preparation. Root-owned
verification runs the affected master/derived-layout LVS methods after the
generator prerequisite is frozen, then actual native PEX/STA for upper composition.
`generatedInverterBaselinePassesActualNativeDRC` executes only the public
`LayoutGDSDRCBackend` through `DefaultDRCEngine` with the generated `master.gds`
and unchanged `technology.json`, no waiver, and required antenna-rule admission.
It distinguishes execution success/completion from the clean verdict, preserves
actual diagnostics, checks report/manifest/log persistence and artifact integrity,
and rechecks original file digests. A failed clean verdict blocks candidate
acceptance composition; rule decks and geometry are not adjusted by that test.
