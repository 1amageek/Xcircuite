# PEX Flow Composition

## Purpose and Scope
Own native PEX availability admission, immutable input capture, and the PEX stage executor. Parent: [Xcircuite module](../DESIGN.md). No children. Runtime-spec dispatch remains the module composition root.

## Responsibilities and Boundaries
Host composition resolves exact flow artifacts and captures declared bytes. Core owns `PEXNativeInputReference`, budgets and calibration identity. PEXEngine owns numerical configuration, calibration semantics, extraction, native executable identity and retained retry. DesignFlowKernel owns ledger, approval and resume.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Module](../DESIGN.md) | parent | Runtime input admission and dispatch | Host composition | Direct and runtime-spec native admission agree |
| [Core NativeInput](../../../../../Products/PEXEngine/Sources/PEXCore/NativeInput/DESIGN.md) | depends on | Actual typed reference and location replacement | Input schema authority | No duplicated budgets or inferred calibration |
| [NativeInputCapture](../../../../../Products/PEXEngine/Sources/PEXPersistence/NativeInputCapture/DESIGN.md) | depends on | Bounded local read and exact capture | Immutable native inputs | Document identity alone does not bind referenced configuration |
| [PEXRuntime](../../../../../Products/PEXEngine/Sources/PEXRuntime/DESIGN.md) | depends on | PEXRunRequest/result/retry | Actual native dispatch | No external fallback; retained outputs remain integrity checked |
| [DesignFlowKernel](../../../../DesignFlowKernel/DESIGN.md) | depends on | Artifact references, ledger and same-run resume | Flow lifecycle | Passing numerical results do not grant qualification |

## Architecture
```mermaid
flowchart LR
  Spec[Runtime PEX spec] --> Admission[Explicit backend / native corners / input]
  Admission --> Input[Native reference document + configuration artifact binding]
  Input --> Core[Decode actual Core reference]
  Core --> Capture[Bounded bytes / configuration identity / calibration IDs]
  Capture --> Snapshot[Immutable host input artifacts]
  Capture --> Originals[Verified original references in declared order]
  Originals --> Consumer[Candidate input consumption receipt]
  Snapshot --> Request[PEXRunRequest nativeInput + execution inputs]
  Request --> Native[Default PEXEngine native backend]
  Native --> Ledger[Retained request / result / artifacts / gates]
  Ledger --> Resume[Review and same-run resume / captured PEX retry]
```

## Contracts and Invariants
Native backend selection requires explicit nonempty unique corner IDs and native input. Other backends reject unused native input. Production selection is caller supplied. Runtime native input supplies a reference document and explicit configuration binding; the configuration binding is a digest-bound artifact or stage selector with exact artifact ID. Unbound paths cannot claim expected configuration identity. Existing flow resolution rejects missing, ambiguous, changed, wrong-kind and outside-project artifacts.

`XcircuitePEXNativeInputSpec` adapts existing flow references to the Core schema without redefining it. A single existing flow reference cannot express both document identity and configuration identity, while Core identifies the configuration only by local availability. Therefore this host adapter contains exactly those two references. Calibration identities remain Core-owned.

Document reads are bounded to four MiB and decode `PEXNativeInputReference` directly. Configuration and calibration locations are used as decoded; no relative interpretation or inferred URL is introduced. Configuration bytes must match the explicit expected artifact; calibration bytes must match every Core artifact ID. Bounded captured bytes are persisted immutably before engine dispatch. Core `replacingLocations` performs explicit capture relocation while preserving all budgets and calibration IDs. This closes mutation between host verification and PEX capture without requiring a change to the engine's input contract.

The direct `PEXRunRequest` initializer retains its existing Core native reference. It records the actual configuration capture identity and validates calibration identities rather than inventing a preceding expected configuration identity. Native configuration/calibration captures join layout/netlist and file technology identities in `executionInputArtifacts` and retained flow input artifacts. Host captures namespace logical IDs separately from engine artifact IDs while preserving content identity. Host result success still requires numerical result, manifest coverage, and artifact integrity; producer descriptor roles are preserved in full reference comparison.

Candidate consumption records original bound references actually resolved and byte-verified during preparation, independently from execution capture references. The ordered source sequence is layout, source netlist, native reference document, configuration, Core calibrations in declaration order, base file technology, then file corner technologies in sorted corner-ID order. Core calibration availability resolves through the existing local path reference contract (`input` / calibration input kind / raw format); its Core ID is verified before consumption. Document/configuration and technology preserve the declared producer descriptor. Reused content IDs are admitted once in first-use order; reuse with a different descriptor is rejected. Captured execution references are independently unique by content ID. Candidate declarations must match these actual original references and order; context declarations are never used to manufacture consumption.

Captured process-profile inputs retain each typed primary-deck, corner-deck and
required-view role even when the declared roles share one physical file. PEX owns
these associations in its manifest. The host publishes every exact logical record
and descriptor at the captured availability; same-content and same-producer aliases
use the module's artifact materialization and exact-availability contract. Raw
manifest coverage, ledger retention, review and approval resume preserve the roles.
The capture owner reads and hashes aliased source bytes once per capture operation.

The verified canonical SPEF consumer view is a separate retained materialization with role `primary`, kind `parasitics`, and SPEF format. Its bytes and content ID equal the producer-owned `output` / `pex.spefRoundTrip` artifact. The producer record remains indexed with its exact descriptor for manifest coverage and raw candidate evidence. The primary alias is available to exact stage artifact selectors and retained in result, ledger and review, while the unchanged candidate attester projects only producer `output` records into raw evidence. Candidate PEX uses `pex-run-result` as canonical result; choosing the same-byte SPEF alias as canonical result while retaining producer raw evidence is rejected by the existing result/raw overlap validator.

## Runtime Flows
Validate -> resolve source artifacts -> bounded read and exact identity comparison -> immutable materialization -> retain request -> actual engine -> retain results and manifest artifacts -> gates -> ledger/review/resume. Source mutation cannot change the captured request. PEX retry uses engine-owned captured inputs; flow resume preserves the run plan and existing lifecycle rules.

## State, Ownership, and Lifecycle
Executors and input specs are Sendable values. Host infrastructure owns run-local immutable captures; PEXEngine owns its later run snapshots. No shared mutable state or target-specific synchronization is introduced.

## Failure, Concurrency, and Constraints
Invalid native selection, absent or ambiguous artifact, identity mismatch, unbound configuration, outside-project availability, malformed document and exceeded budgets are explicit typed failures and cannot invoke extraction successfully. Cancellation propagates existing flow cancellation. Configuration and calibration reads obey Core per-file and aggregate budgets.

## Verification and Change Impact
The shared `NativePEXFlowFixture` declares the actual captured conductor scale
of 2000 DBU per micrometer for its supplemental pin profile. Its electrode faces
and mesh span use 2000 units together, preserving the original one-micrometer
source square and analytical resistance. Raw standard-file units cannot replace
the captured coordinate contract consumed by the native input preparer.

[NativePEXFlowIntegrationTests](../../../Tests/XcircuiteTests/NativePEXFlowIntegrationTests.swift) owns the native composition evidence; [PEXFlowStageExecutorTests](../../../Tests/XcircuiteTests/PEXFlowStageExecutorTests.swift) owns existing external and artifact-gate regressions. Focused native production flow tests must execute the real linked backend, retain exact configuration/calibration and technology/corner identities, reload manifest/ledger and retry captured inputs after original removal. Candidate tests execute native extraction with exact original input attestations, reject same-byte wrong descriptors, and verify reused base/corner technology yields one consumption identity. Admission tests must reject missing input, duplicate/empty corners, unused references, altered configuration/calibration and ambiguous/unbound/outside-project input. Existing external readiness and PEX artifact-gate tests remain valid. Dependency adoption verifies exact checked-out revisions in isolated scratch; no domain algorithm changes are owned here.

The optional staSPEFCornerID in the public executor and retained PEX spec
selects a separate STA materialization. The flow decodes the selection,
checks the corresponding successful corner and unique available SPEF record
and replays the default PEX writer against the verified producer bytes.
Only this same IR may enter the PEX canonical terminal writer. Its primary
sta-<producer logical ID> binding is immutable and participates in the
integrity gate and ledger. The raw record and same-byte primary alias retain
their existing identity. Failure to match, serialize or persist fails the
stage. No new state machine or shared storage is required. Additional work
is one sequential pair of writes in memory for the selected corner only,
with cancellation checked between them. STA input limits remain consumer-owned.
Select exactly one explicitly requested extraction corner. Unknown or duplicate
IDs fail with PEX_STA_CORNER_INVALID before creating the raw directory,
materializing a request or invoking extraction.
