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
