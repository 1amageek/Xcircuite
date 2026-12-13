# Release Exact Facts

## Purpose and Scope

Parent: [Xcircuite module](../DESIGN.md). This component adapts authenticated host
database resolution and retained run intents to ReleaseEngine's exact-facts port.
It has no children.

## Responsibilities and Boundaries

Own real lookup, exact snapshot lifetime and successful cleanup before authorized
artifact persistence. ReleaseEngine owns equality, clock, policy and authorization.
DesignDatabase owns authenticated claims, snapshot leases and storage.

## Related Designs

| Design | Relationship | Contract used | Caution |
|---|---|---|---|
| [Module](../DESIGN.md) | parent | Run-owned artifacts and session | Requested bundles are not observed facts |
| [Release](../../../../../Products/ReleaseEngine/DESIGN.md) | depends on | ReleaseExactFactsReading | Observations are point-in-time, not claim pins |
| [Database](../../../../../Foundation/DesignDatabase/DESIGN.md) | depends on | Exact snapshots, historical outcomes, current claims | Own authenticated scope; no storage bypass |

## Architecture

```text
Verified run commit + retained intents -> authenticated session/resolver
    -> held exact snapshots + current claims -> real Release authorizer
    -> successful snapshot/session close -> result persistence
```

## Contracts and Invariants

The root comes from an exact retained successful candidate commit and is checked
against the actual database receipt. Graph facts come from the existing resolver
and database snapshots. Retention facts use retained original requests, historical
operation status and independent current claim reads. Missing/foreign/released
state fails rather than accepting the requested bundle's claims. Graph evidence
and original requests remain byte-verified run artifacts.

## State, Ownership, and Lifecycle

The reader actor holds all snapshots acquired during initial and final resolution.
It closes them after authorization and before authorized output persistence. Its
host-owned session closes at the same boundary. Failed close retains the explicit
cause and prevents an authorized result. Snapshot leases fence GC, not claim release.

## Failure, Concurrency, and Constraints

Use the caller's positive finite dependency and observation budgets. Exact revisions
are immutable; live authorization and claims are rechecked on each observation.
No cross-database atomic claim observation or persistent claim pin is promised.

## Verification and Change Impact

Host tests use real authenticated database handles and exact resolver snapshots,
including release-after-retain, changed generation/root, unavailable scope and
close failure. Release unit readers are not Host authority evidence. Changes to
the Release facts port or Database snapshot/claim contract affect this adapter and
the real CLI authorization consumer.
