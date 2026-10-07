# Physical Inverter Test Support

## Purpose and Scope

Parent: [Xcircuite package](../../DESIGN.md). This regular, test-only support
module owns the single original sample-process inverter master fixture. It has
no children and is not a package product.

## Responsibilities and Boundaries

`PhysicalInverterMasterFixture` generates matching original GDS, LEF, SPICE, RTL
and technology inputs. Its package-visible read-only properties and `write(to:)`
are the sibling test contract. All generation helpers remain private. It owns
no characterization equations, host runtime or production behavior.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Test compilation ownership | Single support owner | No production dependency |
| [Characterization](../PhysicalInverterCharacterizationTests/DESIGN.md) | used by | Master files and digests | Same-master timing evidence | Preserve original bytes |
| [Host](../../Sources/Xcircuite/DESIGN.md) | coordinates with | Physical candidate feedback tests | Native LVS/full-mask evidence | No host implementation dependency |
| [Layout](../../../semiconductor-layout/DESIGN.md) | depends on | LayoutAutoGen/Core/IO/Tech | Actual geometry and standard export | No replacement fixture |

## Architecture

```text
layout public API -> single master writer -> immutable fixture value + files
                       -> characterization tests / host feedback tests
```

## Contracts and Invariants

Both sibling consumers use the same writer, properties and file digest map.
Target movement changes visibility only; geometry, canonical identity, equations,
serialization and original behavioral assertions remain unchanged.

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
proves actual native LVS and parameterized full-mask import. Changing the support
contract requires both consumers to compile and their affected behavior to run.
