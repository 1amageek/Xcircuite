# PDK Identity Handoff Tests

## Purpose and Scope

Native integration evidence for exact PDK identity at the composing host.
Parent: [Xcircuite](../../DESIGN.md). No children.

## Responsibilities and Boundaries

Exercise actual domain stage execution, retained artifacts and ledger bindings.
Database schema composition checks canonical source identity, not database storage
or process qualification. Test resources have per-test temporary owners.

## Related Designs

| Design | Relationship | Contract Used | Cautions |
|---|---|---|---|
| [Xcircuite](../../Sources/Xcircuite/DESIGN.md) | verifies | Exact PDK manifest handoff | Producer role is retained |
| [ManifestLoading](../../../../Foundation/PDKKit/Sources/PDKDiscovery/ManifestLoading/DESIGN.md) | depends on | Exact/discovered admitted generation | No path reread for metadata |
| [PDK database integration](../../../../Integration/PDKDesignDatabaseIntegration/DESIGN.md) | verifies | Canonical process state codec | Database schema requires input role |

## Architecture

```text
Per-test retained fixture -> complete flow binding -> native domain executor
    -> provenance + digest-verified output -> shared run ledger
Admitted PDK source -> canonical database schema codec -> retained identity
```

## Contracts and Invariants

Four native PDK stages retain the supplied output-role manifest reference. Replaced
bytes fail before successful artifacts. Physical replacement admits its own exact
metadata and rejects process/version mismatch before engine invocation. Database
schema round-trip retains all exact source references and refuses output manifests.

## Verification and Change Impact

[PDKIdentityHandoffTests.swift](PDKIdentityHandoffTests.swift) owns these behavioral
assertions. Run the isolated SwiftPM test product with a process timeout. Native
results do not establish WASM/Embedded behavior or tool/process qualification.
