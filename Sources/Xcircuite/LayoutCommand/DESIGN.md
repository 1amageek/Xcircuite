# Layout Command Host Composition

## Purpose and Scope

Compose the native LayoutCommands runner with verified flow artifacts. Parent:
[Xcircuite module](../DESIGN.md). This component owns the host stage executor.

## Responsibilities and Boundaries

LayoutCommands owns command execution, its output/result descriptors and evidence
manifest. This adapter admits those exact artifacts, exports requested layout
views and binds verified content into the flow ledger. It does not reinterpret
producer roles or infer successful execution from the presence of files.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Module](../DESIGN.md) | parent | Stage composition and ledger identity | Host integration | A successful engine result still requires evidence admission |
| [semiconductor-layout](../../../../../Products/semiconductor-layout/DESIGN.md) | depends on | LayoutCommandRunning, result and EvidenceManifest | Native command producer | Preserve its exact artifact descriptors |

## Architecture

```text
LayoutCommandRequest -> LayoutCommandRunner -> document + result + evidence
    -> exact descriptor/content admission -> optional DRC/standard views
    -> FlowArtifactBinding -> persisted run ledger
```

## Contracts and Invariants

- The output document uses the producer role `output-layout-document`, layout
  kind and JSON format. The result uses `layout-command-result`, report kind and
  JSON format. Host logical IDs are independent of these content descriptors.
- Manifest membership compares complete content references: role, kind, format,
  digest and byte count. A role mismatch is an identity mismatch even when bytes
  are identical. The same admitted descriptor is retained in the host binding.
- A failed/unpassed result, absent evidence or changed content cannot pass the
  stage gate or publish successful flow artifacts.

## Runtime Flows

Capture the effective output paths, execute the runner, admit its result and
output content, then export requested views. Only a completed admission permits
successful artifact publication. Cancellation checkpoints remain flow-owned.

## State, Ownership, and Lifecycle

The executor holds immutable configuration and per-invocation local value state.
The runner owns produced files; workspace infrastructure owns their flow binding
and run lifetime. There is no shared mutable state or target-specific isolation.

## Failure, Concurrency, and Constraints

Typed host diagnostics preserve missing evidence, descriptor mismatch, changed
bytes and unpassed status as failures. Native command execution semantics and
resource budgets remain owned by LayoutCommands. This component is host-only.

## Verification and Change Impact

[XcircuiteFlowRuntimeLayoutSignoffTests](../../../Tests/XcircuiteTests/XcircuiteFlowRuntimeLayoutSignoffTests.swift)
uses the actual runner to feed native DRC and verifies retained result identity.
Negative runners remove only result evidence, change only the result role or
mutate saved result bytes. Existing output-path, output-digest and unpassed-status
regressions remain required. Changes to producer descriptors require this adapter
and its ledger assertions to change together. No Metal implementation is changed.
