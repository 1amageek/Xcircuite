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
| [CoreSpice analysis](../../../../Products/CoreSpice/Sources/CoreSpiceAnalysis/DESIGN.md) | depends on | Bounded transient and measurements | Actual solver behavior | Consumed source SHA required |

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

The fixture selects `TransientConfig.preferredMethod: .backwardEuler` under
[CoreSpice analysis](../../../../Products/CoreSpice/Sources/CoreSpiceAnalysis/DESIGN.md).
CoreSpice owns startup and subsequent method selection. This API migration
preserves the explicit tolerances and budgets; it does not establish numerical
equivalence with the former initial-method contract. The existing characterization
runtime methods own that numerical verification after exact dependency adoption.

The two level 1 devices use the pinned native MOS conditions at 300.15 K
for DC and transient analysis. The removed BSIM stress option has no role in
this preparation. Keep the individual device, matrix, allocation, preparation
and numerical limits unchanged. Check the retained grid through PEX and STA.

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

At the fixture boundary, return the original TransientExecutionError carried
by native preparation resource failures or native numerical failures.
Map native execution cancellation to AnalysisError.cancelled, matching
cancellation before startup. Propagate all other native failures intact,
including cleanup failures. Verify both paths with the unchanged tests.

## Verification and Change Impact

[Characterization tests](../PhysicalInverterCharacterizationTests/PhysicalInverterCharacterizationTests.swift)
own the five existing methods and both cancellation arguments. Source-preservation
comparison checks the moved fixture after removing access modifiers and the
necessary explicit default policy initializer. The selected characterization
product must continue to exclude Xcircuite, CLI and provider targets from its
compilation closure. Root-owned bounded preparation and execution verify the
module boundary; this move alone does not establish execution success.

### Explicit diffusion geometry source roles

AD, AS, PD and PS are MOS instance geometry in both the original pinned
CoreSpice schema and the current schema. The analytical law retains its four
explicit zero geometry values on each MOS instance in the generated simulation
deck, rather than placing them in the model coefficient declarations. The
original master.spice bytes and digest remain unchanged. The public SPICE parser
selects the two INV MOS statements and supplies their source line coordinates;
the fixture appends the four assignments only at those checked coordinates.
All model coefficients, device ports, W/L, stimulus, load and numerical policy
remain unchanged. Lowered geometry must show four explicit zeros on both MOS
instances before preparation; missing or different geometry refuses the run.

The retained generated deck contains the assignments actually executed. The
existing characterization runtime methods own the numerical regression proof;
no permissive schema, backend fallback or alternate device law is introduced.

SPICE subcircuit identity is case-insensitive under the public parser default;
INV selection compares that identity rather than requiring uppercase tokens.
The existing wrong-circuit refusal retains a reason identifying declaration
shape, source-coordinate geometry insertion, lowered geometry/count or baseline
ports. These diagnostics preserve every existing circuit admission condition.
