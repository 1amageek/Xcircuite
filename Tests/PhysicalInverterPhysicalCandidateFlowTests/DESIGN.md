# Physical Inverter Physical Candidate Flow Tests

## Purpose and Scope

This test module owns B7.2.2.2.3: two physical candidate siblings from one exact SQLite base, actual five-stage feedback, human rejection/acceptance, reference CAS, retention and qualified collection. Parent: [package design](../../DESIGN.md). Children: none.

## Responsibilities and Boundaries

The fixture composes public production APIs. It owns isolated input assembly and assertions, not database storage, native solvers, routing rules, or promotion policy implementation. The original shared master is generated once and its bytes remain unchanged throughout the run. The complete inspected SPICE library view embeds the original subcircuit bytes and adds the standard document terminator. Standard view inspection uses each canonical PDK asset descriptor and must return the identical complete ArtifactReference. Every library asset has its own cross-view mapping. Technology LEF owns routing-layer declarations; cell LEF owns the unique core site, INV macro and its four actual M1 pin references, rather than redeclaring technology layers. The cell asset explicitly maps its observed M1 references through the corrected PDK inventory contract. All sample electrical coefficients come from the shared electrical support owner; no coefficient fitting or foundry qualification is implied.

## Related Designs

| Design | Relationship | Contract used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Target composition | Owns dependency admission | Root owns the manifest |
| [Master support](../PhysicalInverterTestSupport/DESIGN.md) | depends on | Rule-admitted original mask, four ports and source digests | One original INV owner | Preserve the original SPICE and geometry |
| [Characterization support](../PhysicalInverterCharacterizationSupport/DESIGN.md) | depends on | Actual retained INV Liberty grid | One measured library shared by both siblings | No extrapolation |
| [Electrical support](../PhysicalInverterElectricalTestSupport/DESIGN.md) | depends on | Explicit nonproduction full-material sample law | One coefficient and calibration authority | Preserve all coefficients and calibration meaning |
| [Native input preparation](../../../../Products/PEXEngine/Sources/PEXNative/InputPreparation/DESIGN.md) | depends on | Version-3 durable source-declared bindings resolved after actual capture | Saved selectors name the observed source cell and net | Imported net UUIDs remain document-local; resolved bindings belong to one prepared snapshot |
| [Layout verification](../../../../Products/semiconductor-layout/Sources/LayoutVerify/DESIGN.md) | depends on | Explicit device-aware MOS electrical context | PEX and native DRC use the same device-owned channel interpretation | Physical mask geometry and manufacturing rules remain unchanged |
| [Host module](../../Sources/Xcircuite/DESIGN.md) | depends on | Native stages, verified import, candidate attestation and promotion | Public host composition | Actual retained artifacts, not fabricated success |
| [Providers](../../Sources/XcircuiteDatabaseProviders/DESIGN.md) | depends on | Managed ordinary/exclusive SQLite lifecycle | Real backing database ownership | Close ordinary Runtime and snapshots before maintenance |

## Architecture

```mermaid
flowchart TD
  M[Shared original master and measured Liberty] --> B[Exact SQLite base]
  B --> R[Rejected sibling native ECO and global route]
  B --> A[Accepted sibling native ECO and global route]
  R --> RI[Verified producer result and actual candidate import]
  A --> AI[Verified producer result and actual candidate import]
  RI --> RF[Full-mask TOP projection and actual five feedback]
  AI --> AF[Full-mask TOP projection and actual five feedback]
  RF --> Reject[Human rejection; main unchanged]
  AF --> Accept[Human acceptance; exact main CAS]
  Reject --> Release[Exact claim generation release]
  Release --> GC[Ordinary close then qualified collection]
  Accept --> Protect[Named root and active claim remain protected]
  Protect --> GC
```

## Contracts and Invariants

- Both candidate mutation plans name the identical base revision and exact dependency/schema scope; neither candidate is the other's ancestor.
- The initial source input has four SPECIALNETS and exact cell/top PORT geometry without preconstructed wires or caller-generated tracks. The public native executor derives tracks from the selected source LEF and bounded core, then the actual global router produces the routed canonical base. Both siblings consume that retained routed base; source-grid preparation and full-width access remain lower-owner admission rules.
- New TOP port placement is caller-owned: public inspection reads the exact selected technology LEF, and each TOP center uses the nearest declared horizontal pitch/offset location within its unchanged master PORT's full-width-cap center interval and the bounded core. A 240-DBU square TOP surface contains a 240-DBU access cap only at its center. Original master rectangles and cell source coordinates remain unchanged; no feasible source-grid intersection is an explicit fixture refusal.
- Each source run executes native `moveCell` and native global routing with four SPECIALNETS of 240 DBU width. Its request, result, snapshot, DEF and manifest are retained and resolved publicly.
- Import validates exact gate/PDK/library roots and the real producer pairing. Canonical DEF identity equals producer DEF identity with explicit purpose mapping. Candidate readback preserves the actual routed geometry.
- Public standard-layout import uses that DEF, the selected cell LEF and original full master mask. Derived TOP/U1 retains original INV shapes and both MOS W/L.
- Device-aware native PEX configuration uses the derived GDS's existing source-bound top pins and verifies their rectangles against the retained DEF. Each version-3 source-declared selector records the captured net's actual owning occurrence, source cell name and declared net name; canonical output names remain separate. Actual backend preparation resolves these selectors into its own imported net UUIDs. Electrode faces use actual captured coordinates and pin indices retain the lower owner's exact-input ordering contract. It supplies no supplemental replacement pins. It retains four connected components, four nets, four top-level pins, two devices, and no short/open. Child occurrence pin inventory is preserved and distinguished from the top-level invariant. The native source-connectivity report proves exact required-root-terminal closure against the retained SPICE. TOP and its single INV occurrence each contribute the original four terminal identities, yielding eight distinct source occurrence/node identities. All four extracted root pin nodes match; unmatched extracted nodes, missing required source nodes and checker diagnostics are empty, and no source-connectivity warning is present.
- PEX, DRC and LVS consume the same derived GDS; STA consumes the separately bound PEX canonical terminal SPEF. Preserve the original round trip and same-byte alias. Verify every terminal, operator, endpoint and value in both exports against the same IR. Distributed IR and SPEF operators remain intact. Native STA uses its documented cap-load reduction, not distributed RC propagation.
- The actual measured Liberty grammar separates signal `pin(in/out)` from retained `pg_pin(vdd/vss)` and their related power/ground metadata. The parsed `TimingCell.pins` inventory must equal `in/out` before timing design assembly. The Native STA fixture projects only those two instance signal connections; all four top-level ports and nets, four physical instance connections, original Liberty bytes and complete SPEF remain unchanged. This independent timing projection claims neither a mapped receipt nor power/ground timing analysis. No supply pin is fabricated as a normal timing pin or arc.
- Native DRC explicitly requests `deviceAwareMOS` through the public DRC options, matching the PEX electrical interpretation. The actual retained DRC request must preserve that selection. The lower owner separates MOS channels for electrical connectivity while physical DRC still evaluates the original full mask and rules; no device inference, geometry replacement or short-diagnostic suppression is used.
- Actual effective output load and input slew must lie within every measured Liberty table. Out-of-grid input fails; coefficients, source geometry and SPEF are not adjusted to obtain success.
- Five stage results and runtime-produced attestations bind the exact candidate receipt. Physical review consumption includes the manifest and every artifact named by it.
- Rejected approval produces a rejected policy decision and no authorization. Accepted approval binds the same commit, diff and evidence, then updates `main` with exact generation/revision CAS.

## Runtime Flows

Source producer runs and candidate verification runs have separate identities. Verification runID equals commit execution runID. Actual retained result resolution precedes immutable candidate submission. All feedback completes before the human promotion decision.

## State, Ownership, and Lifecycle

Every test invocation owns one UUID directory, workspace store and backing database directory. Two candidate claims protect revisions before review. Rejected release uses the observed claim generation; accepted protection remains active. Every opened snapshot closes explicitly, then ordinary Runtime closes, then a public qualified maintenance Runtime opens the same backing. Collection removes only the rejected sibling; base and accepted exact snapshots remain readable. Retained filesystem artifacts survive database collection.

## Failure, Concurrency, and Constraints

The fixture owner selects `maximumInputBytes: 16 * 1024 * 1024` for native STA before a fresh run's initial immutable plan. The retained complete SPEF measured 9,012,063 bytes; the prior retained run's other exact inputs measured 777 bytes (design), 2,276 bytes (Liberty), 91 bytes (SDC) and 3,929 bytes (PDK manifest). This operational selection uses the host's [positive per-input byte-ceiling contract](../../Sources/Xcircuite/TimingSTA/DESIGN.md). The fixture preserves original master, measured Liberty, constraints and PDK source bytes, distributed SPEF operators, sample laws and characterization. It never changes the ceiling during same-run resume. An input above the selected ceiling remains a structured capacity refusal. These observations belong to this nonproduction fixture and its retained inputs.

The suite has one lifecycle method and a bounded time limit. It shares no mutable fixture state with other suites. Actual native failure, stage failure, grid refusal, unknown mutation/retention outcome or close failure is a test failure with retained diagnostics; none becomes a successful placeholder. The native routing technology input uses the admitted LEF routing subset: units, direction, pitch, offset, width and spacing, with the unique site supplied by the unchanged cell LEF. Manufacturing geometry rules remain owned by the original canonical technology JSON consumed by native TOP DRC. Unsupported LEF manufacturing-grid declarations are not asserted as native routing capability. Actual routed TOP DRC admission and PEX grid admission are runtime observations to be established, not inherited from the standalone master proof.

## Verification and Change Impact

`prepareFreshCandidateForStudioResume` reuses the CLI fixture's public candidate
setup, with fresh operation, candidate-plan and run identities in a retained
workspace selected by `LSI_SAME_CANDIDATE_OUTPUT_ROOT`. It requires an attested
`created` ledger with no flow plan or executed stages, validates every declared
verification input, preserves original master digests and verified Liberty bytes,
and writes `studio-fixture.json` plus the existing runtime/dispatch documents.
The database closes before the prepared root is handed to Studio. This method
proves preparation only; Studio owns failure, review, rejection, approval and
successful same-run resume through its actual public consumer.
Fresh public GDS export timestamps have a new content identity; authored inputs,
Liberty bytes and geometry remain unchanged, and the fresh master bytes stay
immutable throughout the Studio loop.

`sameCandidateBuiltCLIAvailabilityRepairApprovalAndResume` uses the built
`xcircuite-flow` executable with the existing native candidate and five-engine
feedback profile. It creates a genuine output-directory obstruction, retains the
failed run, removes that obstruction, and resumes the identical candidate and
immutable plan into its human review gate with status `blocked`. A persisted
rejection makes another resume `failed` without advancing any stage; approval
then permits the same run to finish. Exact commit, plan bytes, original
source digests, ledger revisions, diagnostics, and review artifacts remain
inspectable. This is availability repair. Geometry repair is proved separately
by the sibling-from-one-base lifecycle below; an immutable candidate is never
mutated in place. The CLI proof is explicitly enabled by
`LSI_XCIRCUITE_FLOW_EXECUTABLE`, and captures each invocation's raw output with
bounded process execution in the newly selected evidence directory.

`exactCandidateGraphAndCurrentClaimComeFromTheDatabase` composes the real
authenticated SQLite handle, candidate outcome, retained retention request,
exact resolver snapshots and current claim lookup. The default release
authorizer receives these facts and rejects independently invalid signoff and
approval evidence. Releasing the real claim makes the same retained historical
receipt inadmissible. This proves facts intake and refusal, not production tool
qualification or human publication authority.

`sameBaseNativeCandidateRepairReviewAndCollection` proves source identities, actual candidate snapshots, all five feedback/attestations, rejection, exact acceptance CAS, active-claim refusal, release/collection and accepted/base preservation. Changes to routing/import, capture units, sample law, characterization, attestation consumption, retention or collection require this owner proof; root owns build, focused runtime, integration review and commit.

The extraction deck is opaque digest-bound bytes. Its declared format is
`unknown`, matching the existing LVS canonical extraction-deck slot. The fixture
preserves the deck bytes, profile digest and strict materialization verifier;
textual file contents do not declare a parsed text-deck contract.

Approval publication uses the workspace typed approval contract: encode the
original `FlowApprovalRecord` with `JSONEncoder` and `sortedKeys` only, preserving
the default date strategy. Derive the action output content identity from exactly
those bytes. Characterization presentation formatting does not own approval
publication. The workspace's pretransaction canonical-payload rejection and
ledger atomicity remain unchanged.

Post-verification policy reports use action-owned terminal publication. A rejected
policy evaluation publishes its actual decision once through public
`appendActionArtifact`, with exact retained inputs and a content-derived output
reference. Successful action status describes completed evaluation; the decision
retains its rejected verdict and carries no authorization. Accepted decision and
authorization publication belong exclusively to the existing candidate promotion
policy store before the promotion executor. Readback checks exact stored values
and references; terminal lifecycle and execution timestamps remain unchanged.
General artifact persistence cannot append reports to a completed run. Candidate
CAS, stale-CAS rejection, exact claim release and qualified collection continue
through their existing database owners after publication.

The source router owns finite geometry and search allowances derived from the
admitted design and technology. Use those checked allowances for all three
routes. A separate 65,536-check caller ceiling rejected the original input
during routing before candidate construction. Retain this case as a refusal
test. The database validation allowance of 65,536, route dimensions, original
endpoints and checks on the resulting geometry are unchanged.
