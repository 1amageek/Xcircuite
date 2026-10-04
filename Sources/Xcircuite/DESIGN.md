# Xcircuite Module

## Purpose and Scope

Compose exact domain inputs with host flow execution. Parent:
[Xcircuite package](../../DESIGN.md). Child: [TimingSTA](TimingSTA/DESIGN.md).
Child: [PEX](PEX/DESIGN.md). Child: [LayoutCommand](LayoutCommand/DESIGN.md). Other existing host composition remains under the parent package contract.

## Responsibilities and Boundaries

Own runtime-spec composition, artifact resolution and domain stage adapters.
Domain engines own algorithms, semantic input admission and raw observations.
DesignFlowKernel owns flow lifecycle, approval and resume.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Exact host input and artifact identity | Host composition | Stage wiring is not process qualification |
| [TimingSTA](TimingSTA/DESIGN.md) | child | Explicit source/corner mapping | STA request composition | Global corners do not imply library support |
| [PEX](PEX/DESIGN.md) | child | Exact native input capture and PEX stage execution | Native flow composition | Native configuration expected identity is separately bound |
| [LayoutCommand](LayoutCommand/DESIGN.md) | child | Exact producer artifact admission | Native layout flow composition | Logical IDs do not replace producer roles |

## Architecture

```text
Runtime spec -> validated domain stage adapter -> exact artifact resolver
    -> domain request / engine -> retained request, result and flow gate
```

## Contracts and Invariants

Domain source identities survive host artifact rebinding. Component-owned
admission applies both to runtime-spec validation and direct execution. Domain
semantic failures remain explicit blocked results and cannot pass a flow gate.

## Runtime Flows

Runtime spec declares inputs and constructs stage executors. Each adapter resolves
verified input identities, records the request, invokes the domain engine and
retains the result for the ledger. Approval/resume consumes exact retained state.

## State, Ownership, and Lifecycle

Stage configuration is value state. Workspace infrastructure owns artifact
materialization and run lifetime; engines own domain analysis state.

## Failure, Concurrency, and Constraints

Cancellation remains a flow cancellation. Input, domain and integrity failures
remain observable. Adapters do not invent source mappings or unverified defaults.

## Verification and Change Impact

Component tests own exact request/result behavior. Runtime-spec input and executor
coverage tests verify composition and serialization. A component input change
requires updating its explicit runtime fixtures and typed callers.
