# Physical Stage Import

## Purpose and Scope

Compose one retained successful physical stage into a canonical immutable database
candidate and record explicit revision-retention outcomes. Parent:
[Xcircuite module](../DESIGN.md). No child units. This component owns no physical
algorithm, geometry approximation, autonomous planner, approval or release.

## Responsibilities and Boundaries

The importer verifies bounded artifact bytes, exact source bindings and pairing
between the retained snapshot and producer DEF. PhysicalDesignCore owns
source-bound admission and deterministic standard export; PhysicalDatabaseSchema
owns canonical ordering and payload admission. Execution observations remain in
retained raw stage artifacts. The CLI owns authenticated host/mount composition;
the retention hook uses only DesignDatabaseHandle public retention operations.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Module](../DESIGN.md) | parent | Registered stage then import | Host composition | Registration is not verification or qualification |
| [PhysicalDesignCore](../../../../../Products/PhysicalDesignEngine/Sources/PhysicalDesignCore/DESIGN.md) | depends on | Bounded source-bound deterministic DEF export | Original physical authority | Equality proves serializer/content pairing, not independent physical signoff |
| [Physical database](../../../../../Integration/PhysicalDesignDatabaseIntegration/DESIGN.md) | depends on | PhysicalDatabaseState and mutation-plan compiler | Canonical physical facet | Process source references must survive canonicalization |
| [DesignDatabase](../../../../../Foundation/DesignDatabase/DESIGN.md) | depends on | Exact submit and authenticated retain | Candidate identity and reachability | Unknown outcomes never prove active protection |
| [Flow kernel](../../../../DesignFlowKernel/DESIGN.md) | depends on | Candidate attestations and decisions | Verification and human authority | Actual consumed inputs and candidate identity are mandatory |

## Architecture

```text
retained successful physical stage
    -> verified result/request/manifest/raw snapshot/original DEF
    -> original bounded source-bound exporter -> identical DEF bytes
    -> explicit observation projection + purpose-binding mapping
    -> PhysicalDatabaseMutationPlanCompiler -> existing CandidatePlanExecutor
    -> mutation execution persistence
    -> caller retention intent + exact commit receipt -> public request digest -> RevisionRetentionExecutor
    -> typed protected/unprotected outcome artifact and ledger -> shutdown
```

## Contracts and Invariants

- Register existing physicalDesign executor IDs through stage-then-import; direct
  canonical.replace.physical.implementation keeps its existing operation identity.
- Gate, PDK and library bindings refer to the exact candidate base revision and
  actual base facet roots; no implicit latest dependency or replacement identity.
- Result, request, manifest, snapshot and DEF references must agree. Successful
  typed decoding alone cannot establish snapshot/DEF pairing.
- Preserve every original output reference, descriptor and producer in retained
  stage evidence. Canonical state requires input/layout/def purpose; its separate
  reference has the same content ID as the producer DEF. Mapping evidence names
  both references without inventing producer metadata.
- Canonical projection separates only placementProof, routingEvidence and
  repairProofs. The full original snapshot and observations stay retained outside
  canonical state. Process source references and all physical state survive.
- Physical candidate verification requires the existing physical.review,
  pex.extract, timing.sta, drc.native and signoff.lvs contracts plus human review
  and approval. Each attestation binds exact candidate/semantic graph/commit
  receipt/actually consumed inputs. Caller ToolTrustRequirement and validated
  qualification records own trust; an attestation or successful run does not.
- Retention intent, target mount, claim/reason/evidence/operation identity and
  authorization grants are caller supplied. Match the committed candidate exactly
  before retain. Assemble the exact request with the public retaining-request digest
  from the applied receipt, never an unconfirmed candidate revision. The caller
  evidence digest must match the retained candidate plan artifact. No synthesized
  authorization or automatic alternative revision.

## Runtime Flows

Import performs bounded reads and pairing before compiling one canonical facet
replacement. Existing public candidate execution submits against the exact base
and dependency lock, then retains immutable mutation evidence. The physical-only
CLI branch invokes retention after that persistence. A retention failure never
removes a successful mutation record or becomes protected success. Store the
terminal outcome and its ledger action before authenticated-session shutdown.

## State, Ownership, and Lifecycle

Configuration and decoded artifacts are immutable Sendable values. The export
source store is an actor: it reserves each declared byte charge before await,
keeps bounded verified source data, rejects undeclared bindings, and admits no
writes. This owner and isolation are shared source with no target-specific raw
state branch. Original
physical owners scope exporter resources; host input readers own bounded reads.
Physical domain logical IDs may be paths, while the flow reader admits tokens.
The read adapter hashes the sorted encoding of the full ArtifactReference into a
reader-only token: content identity and descriptor purpose distinguish bindings;
same-content/same-purpose aliases can share that token. Declared domain bindings,
original logical IDs, references, availability and producer evidence stay intact.
The read token is not a retained artifact or replacement producer identity.

No pointer, raw shared state, global policy or platform synchronization branch is
introduced. Existing workspace persistence and authenticated session owners retain
their public concurrency/shutdown contracts.

## Failure, Concurrency, and Constraints

Artifact count/role/format/identity, base binding, export pairing and resource
failures remain checked failures. Limits originate in the candidate edit budget
and explicit exporter policy, not guessed work defaults. Active applied retention
for the exact candidate proves protection. Rejected, in-progress and unknown
outcomes are explicitly unprotected; existing bounded reconciliation uses the
same immutable request. Failed retention preserves its structured reason.

## Verification and Change Impact

Physical stage-import tests exercise the real native stage artifacts, unchanged
raw observations, canonical process-source preservation, same-content wrong-role
inputs, altered snapshot/DEF/result identities and exact-base mismatches. Physical
terminal tests cover granted/missing-grant, applied/rejected/unknown retention,
request mismatch and retained mutation evidence after retention failure. Existing
registered verification tests check the five actual stage contracts and human
requirements. Host source preparation is not build/runtime proof; focused tests
and final same-design fixture execution follow immutable lower API handoff.

The minimal public importer proof is
`PhysicalDesignFlowStageExecutorTests.nativePhysicalStageOutputCompilesCanonicalCandidate`:
it executes the existing source-bound native floorplan fixture, imports its actual
retained artifacts, decodes the canonical plan payload and checks process sources,
unchanged producer bytes and explicit purpose mapping. A stale gate root is refused
without producing a plan. Full five-engine same-design feedback and human decisions
remain the subsequent system integration proof; this local proof does not qualify
those tools or establish physical signoff.

The same-candidate integration fixture locks its generated inverter master GDS,
LEF, logic and SPICE before seeding the immutable baseline. Extra mask and SPICE
views are manifest/request inputs, while processAssets remains LEF-only. The
actual proposed DEF selects masters, poses and routes. Public Layout I/O composes
that DEF with the retained full mask, and typed derivation lineage retains the
exact source references, output reference and conversion policy. Geometry
comparisons and mismatch/tamper rejection belong to that derivation proof;
generic attestations prove only declared actual consumption. Each real tool
consumes the derived standard bytes and emits its own result/attestation. The
caller explicitly selects unknown development trust, with no passing health or
independent qualification requirement; actual qualifications and limitations
remain unchanged. Human accept/reject and public receipt-bound retention/GC
protection are required separately from this geometry and tool proof.
