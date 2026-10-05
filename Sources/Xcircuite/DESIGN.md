# Xcircuite Module

## Purpose and Scope

Compose exact domain inputs with host flow execution. Parent:
[Xcircuite package](../../DESIGN.md). Child: [TimingSTA](TimingSTA/DESIGN.md).
Child: [PEX](PEX/DESIGN.md). Child: [LayoutCommand](LayoutCommand/DESIGN.md).
Child: [ElectricalStandardLayout](ElectricalStandardLayout/DESIGN.md).
Child: [PhysicalStageImport](PhysicalStageImport/DESIGN.md).
Other existing host composition remains under the parent package contract.

## Responsibilities and Boundaries

Own runtime-spec composition, artifact resolution and domain stage adapters.
Domain engines own algorithms, semantic input admission and raw observations.
DesignFlowKernel owns flow lifecycle, approval and resume.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Exact host input and artifact identity | Host composition | Stage wiring is not process qualification |
| [ToolQualification](../../../ToolQualification/DESIGN.md) | depends on | Declared execution identity in ToolEnvironment | Retained record admission | Declared identity does not independently qualify an image |
| [TimingSTA](TimingSTA/DESIGN.md) | child | Explicit source/corner mapping | STA request composition | Global corners do not imply library support |
| [PEX](PEX/DESIGN.md) | child | Exact native input capture and PEX stage execution | Native flow composition | Native configuration expected identity is separately bound |
| [LayoutCommand](LayoutCommand/DESIGN.md) | child | Exact producer artifact admission | Native layout flow composition | Logical IDs do not replace producer roles |
| [ElectricalStandardLayout](ElectricalStandardLayout/DESIGN.md) | child | Actual route width and lossless square-cap projection | Electrical preparation | Unknown dimensions cannot be supplied by configuration |
| [PhysicalStageImport](PhysicalStageImport/DESIGN.md) | child | Exact physical import and explicit candidate retention | Canonical candidate composition | Raw observations and qualification remain external |

## Architecture

```text
Runtime spec -> validated domain stage adapter -> exact artifact resolver
    -> domain request / engine -> retained request, result and flow gate
```

## Contracts and Invariants

Domain source identities survive host artifact rebinding. Component-owned
admission applies both to runtime-spec validation and direct execution. Domain
semantic failures remain explicit blocked results and cannot pass a flow gate.
Native electrical runtime composition injects the workspace artifact root ID into
the public verified filesystem reader and local output store. Bound references
retain their exact identity and availability; the standalone engine default root
is not authority for host artifacts. Both signoff and corpus factories use this
explicit host root. Developer callers inject the same public reader into source
extraction; no location or digest is inferred from an artifact name.

For external PEX selections with an explicit nonblank executable path and an
expected producer build, the descriptor retains that path and executable SHA-256
as an executable ToolAsset in its environment. Qualification record attachment
compares this declared image identity through the existing exact environment
comparison; a record for another build cannot qualify the current selection.
This performs no executable I/O. PEXEngine remains responsible for executable
admission and measured producer comparison. In-process and unresolved selections
do not acquire invented executable assets or additional qualification claims.
All PEX selections also retain their exact expected producer through the public
ToolEnvironment execution identity contract. Existing record attachment rejects
a missing or mismatched retained producer when the current selection declares
one, including native selections without an executable path. This comparison
adds no image I/O; the native engine remains the measured-producer authority.

Native simulation resolves SPICEAnalysisOptions once per parsed invocation. Its
loweringConfiguration, deviceRegistry and validated operatingConditions compose
one admission; initial binding, every DC sweep rebind and seeded Monte Carlo
lower/bind use that same resolved policy and conditions. Level54 preparation
budgets are explicit deck intent, never model parameters or host defaults. Parsed
noise intent is carried by those factories before topology preparation. Missing
BSIM4 policy and lower numerical failures propagate as typed errors; failed
admission cannot publish a successful waveform or execution record.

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

[XcircuiteQualificationExecutableBindingTests](../../Tests/XcircuiteTests/XcircuiteQualificationExecutableBindingTests.swift)
checks old-image record admission followed by typed rejection when the same path
and version request a different actual image digest. Existing qualification record
integration tests cover record attachment and unqualified binding behavior. These
are trust binding fixtures, not independent process or foundry qualification.

[XcircuiteQualificationNativeImageBindingTests](../../Tests/XcircuiteTests/XcircuiteQualificationNativeImageBindingTests.swift)
uses the public native image measurement to reject a conflicting declared record
build and an absent record producer without inventing an executable asset. Its
positive precondition is record adoption, not native process qualification.

[BSIM4SimulationCompositionTests](../../Tests/XcircuiteTests/BSIM4SimulationCompositionTests.swift)
checks explicit Level54 OP/DC/Monte Carlo composition, typed missing preparation
policy, source temperature and actual output noise. CoreSpice owns model equations
and preparation; these tests prove the host public composition, not foundry
qualification. Changes to those factories require rechecking all host bind paths.
