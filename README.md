# Xcircuite

Xcircuite is the headless composition runtime for an `.xcircuite` workspace. It
connects exact DesignDatabase revisions, domain engines, design changes, verification,
review policy, and release evidence without becoming a domain algorithm or storage
backend.

## Responsibility

| Xcircuite owns | Xcircuite does not own |
|---|---|
| Workspace manifests, mounts, provider profiles, and session lifetime | DesignDatabase pages, indexes, WAL, or recovery |
| Exact dependency-graph resolution and separate resolution evidence | Domain IR semantics or validation algorithms |
| Admission and execution of design changes written by an agent or a person | Choosing goals, changes, amounts, or priorities; an `AgentHarness` facade |
| One-database candidate execution, receipts, diffs, and reconciliation | Cross-database write transactions |
| FlowRuntime stage composition and exact verification dispatch | Engine verdict logic or direct tool fallback paths |
| Run ledger, review/resume plumbing, protected-reference CAS, release composition | Human approval policy, tool qualification policy, or release authorization |

## Public products

| Product | Role |
|---|---|
| `Xcircuite` | Workspace, registry, candidate, flow, ledger, and promotion contracts |
| `XcircuiteDatabaseProviders` | Host-only provider composition through the fixed database framework |
| `XcircuiteFlowCLISupport` | Typed command dispatch reusable by hosts |
| `xcircuite-flow` | Headless CLI |

## Readiness

The complete generic Agent lineage is behaviorally verified. Production readiness
still requires installed tools, a real PDK, and independent oracle evidence; missing
external qualification never falls back to synthetic success.

## Start here

```bash
swift build
swift run xcircuite-flow help
```

## Documentation

- [Requirements and responsibility boundary](SPEC.md)
- [Detailed runtime and CLI reference](docs/reference.md)
- [Flow artifact schema](docs/flow-runtime-schema.md)
- [DisplayDriver verification architecture](docs/display-driver-architecture.md)
- [Current remaining work](REMAINING_TASKS.md)
- [Engine package integration](ENGINE_PACKAGE_INTEGRATION.md)
