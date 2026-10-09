# ProfileExecutionTests

## Purpose and Scope
This dedicated host test target proves the [ProfileExecution component](../../Sources/Xcircuite/ProfileExecution/DESIGN.md) using finite, independent temporary workspaces and real CPU simulation, STA, and SQLite inputs. Parent: [Xcircuite](../../DESIGN.md). Children: none.

## Responsibilities and Boundaries
Own actual composition evidence, before-dispatch refusal, retained input lineage, resume admission, and resource shutdown. Domain numerical/parser contracts belong to their lower test owners.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [ProfileExecution](../../Sources/Xcircuite/ProfileExecution/DESIGN.md) | depends on | Prepared execution and exact profile replay | Host behavioral proof | CPU/macOS only |

## Architecture
```text
Fixture exact inputs -> public Host executor/runtime -> real domain prepared owner -> immutable ledger
```

## Contracts and Invariants
Every test owns a UUID workspace. Spies observe numerical dispatch while delegating successful execution to the real engine. Evidence must show actual values and full references; source declarations alone cannot establish execution.

## Verification and Change Impact
Run the standard focused `ProfileExecutionTests` product with a bounded timeout. Registry/start/end event counts must be nonzero and agree. Profile, preparation, persistence, factory or resume changes require the corresponding behavioral tests.

The database fixture creates a real managed SQLite database through authenticated
WorkspaceRuntime grants, invokes the registered profile compiler through the
candidate executor, and preserves canonical review/approval requirements without
promoting `main`. A new provider/session cold-opens the candidate's exact revision.
The CLI test uses the real databaseHost context for run, content-bound human gate
approval, and resume. Wrong database/revision/facet/lock, denied read authority,
missing source-root authority, and changed source bytes must refuse. Both held
approval results and successful results are freshly checked before reuse.

`ProfileFailureTests` owns regression evidence for verdict consistency and failure
publication: real prepared CPU execution with corrupted retained evidence,
undeclared include versus configuration mismatch, exact cause context and phase,
immutable reasons across failed retries, typed failure-publication refusal, and
strict schema decoding. STA uses the same publication path and is checked through
the real prepared timing fixture. These proofs require actual API execution and
verified JSON artifacts; diagnostic text matching is not a cause classification.

Runtime-resistance composition verifies the current boundary explicitly: ordinary
CoreSpice APIs own the runtime resistor law, while the bounded prepared SPICE
transform rejects nonliteral expressions before numerical dispatch. The host
regression must retain a preparation failure, dispatch count zero, and no
simulation waveform/result artifact; lower runtime success must not be promoted
into an unadmitted prepared capability.
