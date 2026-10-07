# Physical Inverter Characterization Support

## Purpose and Scope

Parent: [Xcircuite package](../../DESIGN.md). This regular, test-only support
module owns the single same-master analytical characterization fixture. It has
no children and is not a package product.

## Responsibilities and Boundaries

`PhysicalInverterCharacterizationFixture` owns bounded actual CoreSpice runs,
signed crossing measurements, Liberty generation and retained artifact validation.
Package-visible operations and evidence values are the sibling test contract.
Its internal generation helpers remain internal or private. It owns no host
runtime, PEX composition, production API or foundry qualification.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Test compilation ownership | Single fixture owner | No production product |
| [Master support](../PhysicalInverterTestSupport/DESIGN.md) | depends on | Master files and digests | Original inverter identity | Preserve original bytes |
| [Characterization tests](../PhysicalInverterCharacterizationTests/DESIGN.md) | used by | Actual runs and retained validation | Existing five methods | Preserve every assertion |
| [CoreSpice analysis](../../../CoreSpice/Sources/CoreSpiceAnalysis/DESIGN.md) | depends on | Bounded transient and measurements | Actual solver behavior | Consumed source SHA required |

## Architecture

```text
master support -> characterization support -> characterization tests
              -> sibling host tests consume the same retained fixture contract
```

## Contracts and Invariants

The original equations, policies, measurements, serialization and failure
contracts remain unchanged. One moved fixture owns them; sibling tests do not
copy them. Package visibility exposes only the operations and evidence values
needed by consumers, including the existing default policy initializer.

## Runtime Flows

Explicit source identity and original master digests precede bounded actual runs.
Staged artifacts are validated before atomic publication. Existing retained
evidence can be validated without rerunning the solver.

## State, Ownership, and Lifecycle

Each caller owns its unique root and cleanup. Circuit, solver, cancellation and
staging state remain local to the original operations. No mutable cache is added.

## Failure, Concurrency, and Constraints

Existing typed errors, source/artifact/work budgets, cancellation and failure
cleanup remain unchanged. A failed operation publishes no completed library.

## Verification and Change Impact

[Characterization tests](../PhysicalInverterCharacterizationTests/PhysicalInverterCharacterizationTests.swift)
own the five existing methods and both cancellation arguments. Source-preservation
comparison checks the moved fixture after removing access modifiers and the
necessary explicit default policy initializer. The selected characterization
product must continue to exclude Xcircuite, CLI and provider targets from its
compilation closure. Root-owned bounded preparation and execution verify the
module boundary; this move alone does not establish execution success.
