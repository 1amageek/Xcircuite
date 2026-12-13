# Xcircuite Database Providers Tests

## Purpose and Scope

Parent: [Xcircuite package](../../DESIGN.md). This test module owns the six
existing managed local SQLite authority methods and their file-local helpers.
It has no children.

## Responsibilities and Boundaries

Tests exercise actual participating backing leases, Runtime qualification, path
rejection, process contention and sticky retirement outcomes. `@testable import`
is retained solely for existing descriptor-retirement fault injection. They use
CircuiteFoundation/Core Crypto, Database and DesignDatabaseCore/Runtime directly;
they do not consume Xcircuite, CLI or characterization code.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Test compilation ownership | Isolated selected product | Filter alone does not isolate compilation |
| [Providers](../../Sources/XcircuiteDatabaseProviders/DESIGN.md) | depends on | Owned container and retirement | Actual native backing authority | Preserve public Runtime transfer and fault injection |
| [DesignDatabase](../../../../Foundation/DesignDatabase/DESIGN.md) | depends on | Core/Runtime public API | Qualified authority transfer | No storage bypass |

## Architecture

```text
provider test product -> actual provider -> public Database container
                     -> public DesignDatabase Runtime qualification
```

## Contracts and Invariants

Target movement preserves the complete original test source, behavioral
assertions, private helpers and authorizer. No host/runtime implementation changes
are required. Test isolation is a compilation boundary, not a behavioral shortcut.

## State, Ownership, and Lifecycle

Each method owns unique roots and child lifetimes. The existing Mutex-protected
retirement observations and backing lease release path remain unchanged.

## Failure, Concurrency, and Constraints

Tests retain busy/unsafe-path refusal, concurrent-release completion and identical
sticky close failures. Child-process deadlines and the command timeout remain
bounded; failure cannot become successful retirement.

## Verification and Change Impact

Use `swift build --product XcircuiteDatabaseProvidersTests` for focused preparation
and `swift test --test-product XcircuiteDatabaseProvidersTests --skip-build
--filter ManagedLocalSQLiteAuthorityTests` for all six methods, using the verified
Apple Swift 6.4 release default `swiftbuild` engine. The actual
build plan must exclude XcircuiteTests, Xcircuite and CLI modules. Changing provider
contracts requires these actual native success/failure/concurrency tests.

The selected commands use the same prepared scratch/build path and admitted
exact dependency lock; every invocation has a bounded process timeout. Their
compiled PIF dependency closure and actual registry/event correspondence are
retained under the workspace `b722-prerequisite-closure/test-compilation-ownership`
verification run. Neither selected product includes XcircuiteTests, Xcircuite or
its CLI in its transitive compilation closure. These observations do not claim a
controlled speed multiplier or qualify other build engines/toolchain versions.
