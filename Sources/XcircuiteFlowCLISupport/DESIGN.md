# Xcircuite Flow CLI Support

## Purpose and Scope

Host command composition for typed Xcircuite operations. Parent:
[Xcircuite package](../../DESIGN.md). No child design units.

## Responsibilities and Boundaries

Resolve explicit command inputs, authenticated database mounts and public runtime
operations, and publish their structured outcomes. Domain algorithms and storage
remain with the directly composed libraries. The physical-only candidate terminal
path delegates to [PhysicalStageImport](../Xcircuite/PhysicalStageImport/DESIGN.md).

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Host products | CLI ownership | No canonical workspace-file mutation |
| [PhysicalStageImport](../Xcircuite/PhysicalStageImport/DESIGN.md) | depends on | Explicit exact revision retention | Physical terminal outcomes | Unknown protection remains unprotected |

## Architecture

`command -> authenticated mount -> registered public operation -> persisted outcome -> shutdown -> JSON`

## Contracts and Invariants

The [parameter sweep command](../../SPEC.md#parameter-sweep) uses the same standalone host
configuration and project capability as execute-design-change. Common option
parsing removes the host configuration before command dispatch. The command
retains responsibility for exact ledger selection and edit context resolution.
Only the existing database runner may create a candidate. A point's
verification rejection cannot authorize reference promotion.

Physical execute-design-change requires an explicit retention-intent input naming
its target mount, operation ID, claim ID, reason and evidence digest. Bind that
digest to the retained design change artifact. Construct the exact public
DesignRevisionRetentionRequest from the applied receipt and the public request
digest function; the candidate revision is unknown before commit. Before retain,
match the mount, database and committed candidate revision exactly. Preserve the
existing mutation execution persistence before invoking retention. Publish a
physical-only terminal outcome artifact and action even for a retention failure;
never replace the mutation record or report unresolved protection as success.
Other domain execution APIs and output shapes remain unchanged. Existing explicit
database-retention/status commands own subsequent request reconciliation.

submit-design-change, list-design-operations, create-run and retain-run-input let an
author work without any Xcircuite generator. No command accepts a goal and returns a
change. approve-gate and create-run require the actor kind and supply no default.

## State, Ownership, and Lifecycle

The caller's authenticated workspace session owns database handles. Finish
persistence and shutdown before returning. No CLI global, implicit grant, automatic
claim or alternate candidate revision is introduced.

## Failure, Concurrency, and Constraints

Missing/malformed intent input fails explicitly. Database retention rejection,
unknown outcome and errors remain structured unprotected outcomes. Persistence or
shutdown failures propagate and cannot publish protected success.

## Verification and Change Impact

Physical terminal tests use the actual execute-design-change branch and verify
mutation/outcome artifacts and ledger entries, exact request identity, grants,
rejection and bounded unknown reconciliation. This source preparation awaits the
shared host cache handoff; it does not assert CLI runtime success.

The physical branch accepts `--physical-retention-intent` as bounded caller JSON.
Its evidence digest binds the exact retained design-change artifact. It validates
mount and evidence before mutation, persists mutation evidence first, then stores
raw intent bytes, the exact assembled request and typed retention observation.
The physical output names protectionStatus independently of mutation success.

The corpus CLI passes a single explicit [transient policy](../../SPEC.md#optional-transient-controls-for-waveform-assessment)
to the native runner. Reject duplicate input, unreadable files and invalid
values before reporting a result. Omitted policy selects ordinary execution.
