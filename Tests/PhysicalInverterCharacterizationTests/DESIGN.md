# Physical Inverter Characterization Tests

## Purpose and Scope

Parent: [Xcircuite package](../../DESIGN.md). This test module owns the existing
five same-master analytical characterization methods, including both cancellation
arguments. It has no children.

## Responsibilities and Boundaries

The tests consume the single [characterization support fixture](../PhysicalInverterCharacterizationSupport/DESIGN.md)
and verify its bounded analytical run/table evidence through CoreSpice/CoreSpiceIO
public APIs, TimingCore's public library gate and the shared master contract.
They do not depend on Xcircuite, its CLI or database providers.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Test compilation ownership | Isolated selected product | Execution filter alone does not isolate compilation |
| [Master support](../PhysicalInverterTestSupport/DESIGN.md) | depends on | Package-visible writer and properties | Same original inverter | Single fixture owner |
| [Characterization support](../PhysicalInverterCharacterizationSupport/DESIGN.md) | depends on | Package-visible run and retained validation contract | Single analytical fixture owner | Preserve equations and evidence |
| [Host proof](../../Sources/Xcircuite/DESIGN.md) | coordinates with | Sample-process characterization proof | Evidence semantics | No production qualification claim |
| [CoreSpice analysis](../../../../Products/CoreSpice/Sources/CoreSpiceAnalysis/DESIGN.md) | depends on | Bounded transient and measurements | Actual solver behavior | Consumed source SHA required |
| [TimingCore](../../../../Products/TimingEngine/Sources/TimingCore/DESIGN.md) | depends on | Characterized library gate | Table correspondence | Preserve signed measurements |

## Architecture

```text
shared original master -> characterization support -> actual CoreSpice transient
    -> measured tables / retained manifest / Liberty -> public TimingCore gate
```

## Contracts and Invariants

All original methods, assertions, equations, policies and file identities remain
unchanged. The single fixture moves to the regular characterization support
target; tests retain the assertions. Support dependencies are test-only and
package-visible. No original fixture is copied. Retained evidence identifies
the consumed CoreSpice revision.

## Runtime Flows

The representative run precedes the complete eight-run grid. Existing budget,
cancellation and absent-crossing methods verify failure without publication.

## State, Ownership, and Lifecycle

The serialized suite preserves its existing per-run roots, fresh circuit/solver
ownership and staged atomic publication.

## Failure, Concurrency, and Constraints

Existing typed errors and finite source, artifact and work budgets remain in the
fixture. Both before-start and during-step cancellation cases must execute.

## Verification and Change Impact

Use `swift build --product PhysicalInverterCharacterizationTests` for selected
preparation and `swift test --test-product PhysicalInverterCharacterizationTests
--skip-build --filter PhysicalInverterCharacterizationTests` for execution, using
the verified Apple Swift 6.4 release default `swiftbuild` engine. The
actual build plan must exclude XcircuiteTests, Xcircuite and CLI modules.
Run all five registered methods and both cancellation arguments, with
`LSI_CHARACTERIZATION_CORESPICE_REVISION` set to the consumed source revision and
`LSI_CHARACTERIZATION_OUTPUT_ROOT` set to a retained run root. Execution and
retained digests prove behavior; successful compilation alone is insufficient.

The selected commands use the same prepared scratch/build path and admitted
exact dependency lock; every invocation has a bounded process timeout. Their
compiled PIF dependency closure and actual registry/event correspondence are
retained under the workspace `b722-prerequisite-closure/test-compilation-ownership`
verification run. Neither selected product includes XcircuiteTests, Xcircuite or
its CLI in its transitive compilation closure. These observations do not claim a
controlled speed multiplier or qualify other build engines/toolchain versions.
