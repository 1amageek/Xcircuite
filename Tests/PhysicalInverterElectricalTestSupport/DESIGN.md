# Physical Inverter Electrical Test Support

## Purpose and Scope

Parent: [Xcircuite package](../../DESIGN.md). This regular, test-only support
target owns the single `SampleInverterElectricalLaw` definition. It has no
children and is not a package product. Its scope is nonproduction analytical
test evidence, with no foundry qualification or empirical calibration claim.

## Responsibilities and Boundaries

The support target owns the fixed coefficients, SI units, equations, encoded
field meanings and technology construction. Consumers supply the original
master digest map and own encoding, content identity, calibration artifact
persistence and run cleanup. The law is not fitted to Liberty or adjusted to
admit a measured operating point. Production APIs and numerical extraction
remain owned by their domain packages.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Test compilation ownership | Regular support target shared by sibling tests | No production dependency |
| [Electrical flow](../PhysicalInverterElectricalFlowTests/DESIGN.md) | used by | Fixed law and technology construction | Content-addressed calibration and actual PEX/STA composition | Consumers retain run-local master and calibration identities |
| [PEX electrical model](../../../../Products/PEXEngine/Sources/PEXCore/ElectricalModel/DESIGN.md) | depends on | Analytical rectilinear law, SI ranges and model validation | Public technology construction and admission | Validation failures propagate |
| [Foundation](../../../../Foundation/CircuiteFoundation/DESIGN.md) | depends on | Artifact content identity | Caller-provided calibration identity | This target performs no file access or digest computation |

## Architecture

```text
original master digests -> immutable SampleInverterElectricalLaw -> consumer-owned encoding/calibration artifact
caller-provided calibration ArtifactID + law -> validated public TechnologyIR
law -> nominal PEX corner -> sibling electrical tests
```

## Contracts and Invariants

The package-visible contract consists of the type, `init(masterDigests:)`,
`technology(calibration:)`, `corner` and `cornerID`. Other stored properties
remain internal. Synthesized `Encodable` retains all original stored fields,
including schema `sample-inverter-analytical-electrical-law-v1` and scope
`nonproduction-analytical-law-definition`. Moving the definition changes only
its compilation owner and required access levels; coefficients, SI units,
equations, field meanings and analytical calibration purpose remain unchanged.

The caller's master digest map is retained without modification. Technology
construction binds the caller's calibration identity and validates the model
through the existing public PEX contract. The nominal corner retains the same
identifier, temperature and voltage. A calibration artifact identifies this
explicit law and original master, not measured process qualification.

## State, Ownership, and Lifecycle

All stored properties are immutable values and the type is `Sendable`.
Construction uses only local temporary state. The target owns no shared
mutable state, cache, file handles, workspace or cleanup lifetime. Each consumer
owns its law value and the artifacts encoded from it.

## Failure, Concurrency, and Constraints

Public model validation failures propagate by throws. Existing model dimension
ranges and coefficients remain fixed. The support target introduces no I/O,
retry, fallback or synchronization boundary.

## Verification and Change Impact

The existing [electrical flow tests](../PhysicalInverterElectricalFlowTests/PhysicalInverterElectricalFlowTests.swift)
own actual successful native PEX/STA composition, changed-calibration refusal
and out-of-grid characterization refusal. The parent owns the single stable
build and focused runtime verification after sibling consumers are frozen.
Source comparison against the original definition verifies that this move
changes only package access levels. Runtime evidence remains required for
completion; source identity alone does not prove execution success. Changes
to the law contract require affected sibling consumers to compile and their
electrical behavior to run.
