# Xcircuite Remaining Tasks

Updated: 2026-08-12

Status: the P0/P1 behavioral baseline is implemented and released. Remaining work is
production qualification, measured P2 improvement, and product integrations such as
DisplayDriver. External production evidence must not be replaced with native or
synthetic success.

```mermaid
flowchart LR
  Behavioral["Released behavioral baseline"] --> Product["Product integrations"]
  Behavioral --> Measure["Measured P2 work"]
  Behavioral --> External["External production qualification"]
  Product --> Display["DisplayDriver verification lane"]
  External --> Production["productionQualified"]
```

## Released behavioral baseline

| Capability | Current result |
|---|---|
| Workspace and providers | Managed-local SQLite composition, exact mounts, partial-open cleanup, ordered shutdown |
| Dependency resolution | Exact recursive semantic graph plus separate availability/authority evidence |
| Candidate execution | Registry-selected compiler, one exact database/base, commit reconciliation, exact diff |
| Verification | FlowRuntime-only dispatch, exact candidate/graph inputs, typed stage attestations |
| Planning | Intent and diagnostic translator registry; only registered mutations are proposed |
| Policy and promotion | Persisted evidence, human approval, policy authorization, grant-checked reference CAS |
| Release lineage | Exact release bundle, qualification replay, retention, and lineage revalidation |
| Agent/CLI surface | Workspace/database/query/diff/merge/candidate/run/review/approval/promotion/service operations |
| Acceptance | Two generic sky130 corpora and all canonical P0 facet round trips |

These capabilities are behavioral evidence. They do not imply installed-tool or
foundry production qualification.

## Product integration

| ID | Priority | Work | Completion condition |
|---|---:|---|---|
| XCI-DD-01 | P1 | Implement the verification-only DisplayDriver packages and immutable Xcircuite contribution described in [`docs/display-driver-architecture.md`](docs/display-driver-architecture.md) | Both synthetic corpora bind exact specification, candidate, graph, stage evidence, review, and protected-reference CAS |
| XCI-DD-02 | P1 | Freeze DisplayDriver topology-changing product requirements | Display technology, source/gate scope, channels/code width, protocol/timing, voltage domains, and panel-load envelope are validated content-addressed inputs |

DisplayDriver production qualification is not part of these tasks while no production
PDK or independent foundry oracle is available.

## External production qualification

| ID | Owner | Required evidence |
|---|---|---|
| XCI-Q-01 | Provider qualification | Identity, durability, crash/reopen, concurrent reader/writer, cancellation, shutdown, and unsupported-capability evidence for every production provider profile |
| XCI-Q-02 | Installed-tool workflow | Exact tool, version, PDK, deck/view, license, and environment identities for logic, RTL, DFT, DRC, LVS, PEX, physical, timing, electrical, and release lanes |
| XCI-Q-03 | Independent oracle | Correlation evidence from an independent implementation under the same exact inputs and acceptance policy |
| XCI-Q-04 | Production repair loop | Real PDK-backed diagnostic-to-candidate iterations with rejection, review, resume, promotion, and release evidence |

Absence of these inputs leaves readiness explicitly blocked below
`productionQualified`; it is not a behavioral regression.

## Measured P2 work

| ID | Area | Evidence required before implementation |
|---|---|---|
| XCI-P2-01 | Dependency closure | Graph-size distribution, allocation profile, and semantic-digest cost |
| XCI-P2-02 | Immutable B+tree updates | Representative mutation workload and shared-ancestor rebuild counts |
| XCI-P2-03 | Decoded domain pages | Peak RSS, page lifetime, copy count, and lease-aware eviction workload |
| XCI-P2-04 | Service framing | Per-request decode/digest count and retained throughput/latency measurements |
| XCI-P2-05 | Release/verification artifact reads | Request-scoped read/hash counts before introducing a cache |
| XCI-P2-06 | Symbolic planning breadth | Retained real solver/process cases, proof validation, calibrated costs, and expanded repair corpora |

P2 work starts from measurement. Copies or repeated validation at ownership and trust
boundaries are not removed from static inspection alone.

## Explicit fail-closed boundaries

| Boundary | Required behavior |
|---|---|
| Unsupported compact device model | Typed unsupported; no simpler-model fallback |
| Missing production tool/PDK/oracle evidence | Readiness remains blocked |
| Missing or mismatched candidate evidence | Verification, approval, promotion, and release fail |
| Incomplete production stage coverage | No `productionQualified` state |

## Release checks

Before every Xcircuite release:

1. root `Package.swift` dependencies are exact released tags;
2. no local path, mutable branch, or revision dependency is present;
3. changed source paths build and execute focused success/failure behavior tests;
4. documentation matches the callable implementation and explicit blockers;
5. the annotated release tag and `origin/main` resolve to the same commit.
