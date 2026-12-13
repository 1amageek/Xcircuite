# Xcircuite acceptance

[Package design](DESIGN.md) defines composition. The [host module](Sources/Xcircuite/DESIGN.md)
owns comparison of already generated waveform artifacts.

## Post-layout duty cycle

For each waveform on its own nondecreasing sweep, measure the fraction of
elapsed time at or above the midpoint of its extrema. Each interval is linear.
Zero-duration intervals contribute no time. A trace spanning no time or an
unrepresentable duration has no duty measurement. Preserve existing transition,
frequency and gate semantics. Re-evaluate historical measurements from the
original CSV before reusing them for planning.

| Path | Acceptance |
|---|---|
| CSV → comparison → saved report | Inserting collinear samples must preserve duty. Verify crossing fractions, plateaus, repeated timestamps, a single point and report reload in PostLayoutDutyCycleTests. |
| Simulation → comparison → gate | Compare ring oscillator results against independent integration on both original grids. Preserve frequency and gate failure for the same pair. |

Only invocation-local scalar arithmetic changes. The host service requires
linear time and constant extra storage for the measurement. No new state
transition, shared mutable state, lifecycle or persisted field is introduced.

## Standalone numeric repair

The [CLI composition](Sources/XcircuiteFlowCLISupport/DESIGN.md) must pass
`run-numeric-repair-loop` through the existing authenticated host selection.
Its help remains available without opening storage. No configuration means
no implicit authority. An invalid configuration must fail before run access.

Exercise the normal command entry point with a managed SQLite database, a
retained planning problem and source, an exact base and a bounded candidate.
Require committed candidate evidence and a typed rejection for an independent
LVS mismatch. Reopen the database and verify that main is unchanged.
The command reuses existing session, shutdown and candidate transitions.

### Exact change selection

The default generator includes a nominal reference. For a database repair,
compare whole assignment vectors to the exact source-bound revision before
applying either count limit. A reference equal to that revision must not
consume a candidate or child slot. Keep changed nominals in rank order.
Only proven identical, valid numeric targets can be removed. Missing,
duplicated, nonnumeric or unrepresentable targets still reach normal typed
validation. Ordinary planning retains its reference.

| Condition | Evidence required |
|---|---|
| One slot, base is nominal | A distinct committed child, verified patched value, independent LVS rejection and unchanged main |
| One slot, different nominal | Nominal edit remains first |
| Only unchanged values | No candidate execution and explicit empty-selection error |
| Unknown target | Failed preparation child and original typed error |
| Unreadable or mismatched base | Selection failure before any child |

The [bounded admission model](docs/formal/RepairSelection.tla) checks
read failure, ordered admission, limits and absence of unchanged children.
The actual numeric comparison, SQLite close, artifact identity and LVS outcome
require runtime tests.
