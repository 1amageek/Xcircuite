# Managed Local Database Providers

## Purpose and Scope

Parent: [Xcircuite package](../../DESIGN.md). This host module owns managed-local
SQLite container construction and the participating backing access lease. It has no
children. [Host composition](../Xcircuite/DESIGN.md) consumes its provider contract.

## Responsibilities and Boundaries

The provider selects a managed backing from an absolute root and typed locator,
acquires its OS advisory lease before opening the public `DBContainer.sqlite` facade,
and transfers the live container/resource to DesignDatabase Runtime. Runtime owns
operation drain, snapshot closure, container shutdown and subsequent resource release.
The provider owns no revision storage, collection admission, root audit or sweep.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Xcircuite](../../DESIGN.md) | parent | Host provider composition | Mount profiles select an injected provider | A profile declaration cannot qualify a lease |
| [Runtime architecture](../../../../Foundation/DesignDatabase/DATABASE_FRAMEWORK_RUNTIME_ARCHITECTURE.md) | depends on | Owned container transfer and qualified maintenance resource | Runtime retains the resource through drain and shutdown | One attachment owns all reads admitted under exclusive authority |
| [Maintenance interfaces](../../../../Foundation/DesignDatabase/INTERFACES.md) | depends on | Qualified public revision collection | Authority and authorization are independent | `administer` remains mandatory for collection and global reconciliation |
| [Workspace architecture](../../../../DESIGN_WORKSPACE_ARCHITECTURE.md) | coordinates with | Mount/provider lifetimes | Backing identity is separate from semantic database identity | Remote/shared backing collection remains unsupported |

## Architecture

```text
Managed locator + actual root directory identity
    -> safe directory traversal -> permanent sidecar inode
       -> shared ordinary lease OR exclusive maintenance lease
          -> public DBContainer.sqlite
             -> owned resource -> Runtime attachment
                -> operation drain -> snapshot close -> container shutdown
                   -> sidecar lease release
```

## Contracts and Invariants

Ordinary managed-local opens acquire a nonblocking shared OS lock. The separate
exclusive maintenance provider acquires a nonblocking exclusive lock and only then
issues the qualified resource marker. Both providers use the same permanent sidecar
inode. Busy admission is a typed failure, not a wait or a second unchecked attachment.
Separate provider instances and participating processes therefore arbitrate the same
backing through the OS; a process-local registry is not the authority.

The root is opened as a directory capability. Locator descendants are traversed with
`openat`, `O_DIRECTORY` and `O_NOFOLLOW`; database and lock symlinks are refused.
Existing database and lock files must be regular files with one hard link. The
sidecar is never unlinked as part of close. Root/parent and existing database identities
are checked around public facade construction. Participating owners keep managed
path components and backing identities stable while a resource is live. External
rename/replacement or nonparticipating raw SQLite access is outside this contract.

The raw container return cannot transfer the backing lease lifetime. Managed providers
therefore require owned-container construction; direct raw construction fails explicitly.
Existing Runtime attachment callers select the owned construction contract automatically.
Legacy or remote providers do not receive collection authority.

## Runtime Flows

Admission opens the root and safe descendants, opens/checks the permanent sidecar,
acquires the chosen lock, validates the database identity, and opens the public facade.
Any opening failure shuts down an opened container and releases acquired descriptors.
Successful ownership transfer retains the sidecar descriptor until Runtime closes it.

## State, Ownership, and Lifecycle

The backing lease actor serializes descriptor retirement without suspension. Every
concurrent or repeated release observes its completed success or the same cached
failure. Retired descriptors are never closed again, and a prior close failure cannot
be reported as successful cleanup on retry. The owned resource retains that actor. The container and lease
remain live together; release follows container shutdown, including failed attachment
validation. Runtime close drains accepted operations and closes snapshots before
shutdown. Cancellation does not detach an accepted authority from its owner.

## Failure, Concurrency, and Constraints

The supported qualification is participating local opens on Darwin/POSIX advisory
locks. Shared/remote provider profiles are explicitly unqualified. A caller boolean,
feature declaration, operation reference or digest is not authority. Failure distinguishes
busy backing, unsafe path/identity, OS I/O and required owned construction. Directory
work is bounded by the typed locator segments; lock acquisition does not block.

## Verification and Change Impact

Focused host tests exercise shared/exclusive contention across provider instances and
processes, close/reopen and process termination, actual public SQLite construction,
owned lease transfer, and symlink/hardlink rejection. Real candidate retention/collection
belongs to DesignDatabase Runtime and the host acceptance fixture; a mock lease alone
cannot prove host qualification. Changes to lease transfer require Runtime lifecycle
revalidation; changes to provider selection require workspace mount revalidation.

[ManagedLocalSQLiteAuthorityTests](../../Tests/XcircuiteDatabaseProvidersTests/ManagedLocalSQLiteAuthorityTests.swift) owns the actual local provider, public Runtime transfer, process contention and retirement outcome evidence.

| State | Native Darwin storage/isolation | Read/mutation entry | Shutdown/release | WASM / Embedded |
|---|---|---|---|---|
| Sidecar descriptors and retirement outcome | Backing lease actor; one common implementation | Actor-isolated validation and non-suspending release | Runtime shutdown precedes lease release; failure is sticky | Host-only module imports Darwin; these targets are unsupported, with no raw-state branch |

The six provider methods and ten affected workspace/numeric/process-service methods
execute on Apple Swift 6.4 native macOS. Their event streams, exact fifty-checkout
closure and source hashes are retained in the workspace verification run
`b722-prerequisite-closure`. This evidence does not qualify remote, WASM or Embedded
providers or the upper same-inverter retention workflow.

The isolated [provider test module](../../Tests/XcircuiteDatabaseProvidersTests/DESIGN.md) owns focused compilation and execution without the host or CLI targets.
