import CircuiteFoundation
import CircuiteFoundationCrypto
import Database
import Darwin
import DesignDatabaseCore
import DesignDatabaseRuntime
import Foundation
import Testing
import Synchronization
@testable import XcircuiteDatabaseProviders

@Suite("Managed local SQLite authority")
struct ManagedLocalSQLiteAuthorityTests {
    @Test("Actual provider shared and exclusive opens arbitrate one backing, including root aliases")
    func participatingProviderOpensAndAliases() async throws {
        let root = temporaryRoot()
        defer { removeFixture(root) }
        let locator = try DesignDatabaseLocator(namespace: "authority", segments: ["nested", "database"])
        let registration = try registration()
        let firstProvider = try XcircuiteManagedLocalSQLiteContainerProvider(rootDirectory: root)
        let secondProvider = try XcircuiteManagedLocalSQLiteContainerProvider(rootDirectory: root)
        let exclusiveProvider = try XcircuiteManagedLocalSQLiteMaintenanceContainerProvider(rootDirectory: root)
        let first = try await firstProvider.openOwnedContainer(for: locator, registration: registration)
        #expect(!(first is any DesignDatabaseRuntimeExclusiveMaintenanceContainer))
        let second = try await secondProvider.openOwnedContainer(for: locator, registration: registration)
        await expectBusy { try await exclusiveProvider.openOwnedContainer(for: locator, registration: registration) }
        await first.container.shutdown()
        try await first.release()
        await expectBusy { try await exclusiveProvider.openOwnedContainer(for: locator, registration: registration) }
        await second.container.shutdown()
        try await second.release()
        let exclusive = try await exclusiveProvider.openOwnedContainer(for: locator, registration: registration)
        #expect(exclusive is any DesignDatabaseRuntimeExclusiveMaintenanceContainer)
        await expectBusy { try await firstProvider.openOwnedContainer(for: locator, registration: registration) }
        let alias = root.appendingPathComponent("root-alias", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: root)
        let aliasProvider = try XcircuiteManagedLocalSQLiteMaintenanceContainerProvider(rootDirectory: alias)
        await expectBusy { try await aliasProvider.openOwnedContainer(for: locator, registration: registration) }
        await exclusive.container.shutdown()
        async let firstRelease: Void = exclusive.release()
        async let secondRelease: Void = exclusive.release()
        _ = try await (firstRelease, secondRelease)
        let reopened = try await aliasProvider.openOwnedContainer(for: locator, registration: registration)
        await reopened.container.shutdown()
        try await reopened.release()
        await #expect(throws: (any Error).self) {
            _ = try await firstProvider.openContainer(for: locator, registration: registration)
        }
    }

    @Test("Actual exclusive provider transfers qualification through public Runtime create and open")
    func qualifiedAuthorityTransfersThroughRuntime() async throws {
        let root = temporaryRoot()
        defer { removeFixture(root) }
        let locator = try DesignDatabaseLocator(namespace: "authority", segments: ["qualified-runtime"])
        let registration = try registration()
        let containerProvider = try XcircuiteManagedLocalSQLiteMaintenanceContainerProvider(rootDirectory: root)
        let scope = try DesignAuthorizationSubjectScopeID(high: 93, low: 94)
        let genesis = try DesignDatabaseRuntimeGenesisRequest(locator: locator,
            databaseID: DesignDatabaseID(high: 95, low: 96), genesisRevisionID: DesignRevisionID(high: 0, low: 97),
            authorizationSubjectScopeID: scope, operationID: DesignDatabaseOperationID(rawValue: "qualified-create"),
            declaredFeatureCapabilities: DesignCapabilitySet([]), initialSchemaBundle: registration.designSchemaBundle,
            registrationDigest: registration.registrationDigest)
        let runtime = DesignDatabaseRuntimeProvider(registration: registration, containerProvider: containerProvider,
            authorizationSubjectScopeID: scope, creationRequestedAuthorization: DesignDatabaseAuthorizationGrantSet([.read, .administer]),
            authorizer: ManagedAuthorityTestAuthorizer())
        let handle = try await runtime.create(DesignDatabaseCreateRequest(locator: locator,
            databaseID: genesis.databaseID, genesisRevisionID: genesis.genesisRevisionID,
            operationID: genesis.operationID, initialSchemaBundle: registration.designSchemaBundle,
            declaredFeatureCapabilities: genesis.declaredFeatureCapabilities, requestDigest: genesis.requestDigest))
        let maintenance = try #require(handle as? any DesignDatabaseMaintenanceHandle)
        let operation = DesignDatabaseOperationReference(databaseID: handle.databaseID,
            authorizationSubjectScopeID: scope, operationID: try DesignDatabaseOperationID(rawValue: "qualified-collect"))
        let digest = try DesignRevisionCollectionDigest.request(operation: operation,
            revisions: [handle.genesisRevision], using: SHA256ContentDigester())
        let request = try DesignRevisionCollectionRequest(operation: operation, revisions: [handle.genesisRevision], requestDigest: digest)
        let budget = try DesignRevisionCollectionBudget()
        do {
            _ = try await maintenance.collectRevisions(request, budget: budget)
            Issue.record("The named main root must refuse collection.")
        } catch DesignDatabaseError.revisionStillReachable(let revision, let rootKind) {
            #expect(revision == handle.genesisRevision)
            #expect(rootKind.hasPrefix("named-reference:"))
        }
        #expect(try await maintenance.revisionCollectionStatus(operation: operation, requestDigest: digest, budget: budget) == .notRecorded)
        #expect(await runtime.close() == .closed)
        let reopenedRuntime = DesignDatabaseRuntimeProvider(registration: registration, containerProvider: containerProvider,
            authorizationSubjectScopeID: scope, creationRequestedAuthorization: DesignDatabaseAuthorizationGrantSet([]),
            authorizer: ManagedAuthorityTestAuthorizer())
        let reopened = try await reopenedRuntime.open(DesignDatabaseOpenRequest(locator: locator, expectedDatabaseID: genesis.databaseID,
            requiredFeatureCapabilities: try DesignCapabilitySet([]), requestedAuthorization: DesignDatabaseAuthorizationGrantSet([.administer])))
        let reopenedMaintenance = try #require(reopened as? any DesignDatabaseMaintenanceHandle)
        #expect(try await reopenedMaintenance.revisionCollectionStatus(operation: operation, requestDigest: digest, budget: budget) == .notRecorded)
        #expect(await reopenedRuntime.close() == .closed)
    }

    @Test("Unsafe descendant, database and permanent sidecar aliases are refused before SQLite opens")
    func unsafeBackingPathsAreRejected() async throws {
        let root = temporaryRoot()
        defer { removeFixture(root) }
        let registration = try registration()
        let locator = try DesignDatabaseLocator(namespace: "authority", segments: ["database"])
        let provider = try XcircuiteManagedLocalSQLiteMaintenanceContainerProvider(rootDirectory: root)
        let ordinary = try XcircuiteManagedLocalSQLiteContainerProvider(rootDirectory: root)
        let database = try ordinary.databaseURL(for: locator)
        let outside = root.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let namespace = root.appendingPathComponent("authority")
        try FileManager.default.createSymbolicLink(at: namespace, withDestinationURL: outside)
        await expectProviderFailure { try await provider.openOwnedContainer(for: locator, registration: registration) }
        #expect(!FileManager.default.fileExists(atPath: outside.appendingPathComponent("database.sqlite").path))
        try FileManager.default.removeItem(at: namespace)
        try FileManager.default.createDirectory(at: namespace, withIntermediateDirectories: true)
        let original = outside.appendingPathComponent("original")
        let originalBytes = Data("source remains unchanged".utf8)
        try originalBytes.write(to: original)
        try FileManager.default.createSymbolicLink(at: database, withDestinationURL: original)
        await expectProviderFailure { try await provider.openOwnedContainer(for: locator, registration: registration) }
        #expect(try Data(contentsOf: original) == originalBytes)
        try FileManager.default.removeItem(at: database)
        try FileManager.default.linkItem(at: original, to: database)
        await expectProviderFailure { try await provider.openOwnedContainer(for: locator, registration: registration) }
        #expect(try Data(contentsOf: original) == originalBytes)
        try FileManager.default.removeItem(at: database)
        let sidecar = URL(fileURLWithPath: database.path + ".authority.lock")
        if FileManager.default.fileExists(atPath: sidecar.path) { try FileManager.default.removeItem(at: sidecar) }
        try FileManager.default.linkItem(at: original, to: sidecar)
        await expectProviderFailure { try await provider.openOwnedContainer(for: locator, registration: registration) }
    }

    @Test("Child-process advisory locks contend with actual providers and terminate cleanly")
    func childProcessSharedAndExclusiveContention() async throws {
        let root = temporaryRoot()
        defer { removeFixture(root) }
        let locator = try DesignDatabaseLocator(namespace: "authority", segments: ["database"])
        let registration = try registration()
        let ordinary = try XcircuiteManagedLocalSQLiteContainerProvider(rootDirectory: root)
        let exclusive = try XcircuiteManagedLocalSQLiteMaintenanceContainerProvider(rootDirectory: root)
        let held = try await ordinary.openOwnedContainer(for: locator, registration: registration)
        let database = try ordinary.databaseURL(for: locator)
        let sidecar = database.path + ".authority.lock"
        let script = root.appendingPathComponent("lock-worker.py")
        // The child proves OS lock semantics; full provider construction is exercised in the parent.
        try Data("""
        import fcntl, os, pathlib, sys, time
        fd = os.open(sys.argv[1], os.O_RDWR)
        mode = fcntl.LOCK_SH if sys.argv[2] == 'shared' else fcntl.LOCK_EX
        try:
            fcntl.flock(fd, mode | fcntl.LOCK_NB)
        except BlockingIOError:
            os.close(fd)
            sys.exit(75)
        pathlib.Path(sys.argv[3]).write_text('ready')
        deadline = time.monotonic() + 15
        while not pathlib.Path(sys.argv[4]).exists() and time.monotonic() < deadline:
            time.sleep(0.01)
        os.close(fd)
        """.utf8).write(to: script)
        let ready = root.appendingPathComponent("ready")
        let stop = root.appendingPathComponent("stop")
        let blocked = try worker(script: script, sidecar: sidecar, mode: "exclusive", ready: ready, stop: stop)
        defer { if blocked.isRunning { blocked.terminate() } }
        try await waitForExit(blocked)
        #expect(blocked.terminationStatus == 75)
        await held.container.shutdown()
        try await held.release()
        for mode in ["shared", "exclusive"] {
            if FileManager.default.fileExists(atPath: ready.path) { try FileManager.default.removeItem(at: ready) }
            let child = try worker(script: script, sidecar: sidecar, mode: mode, ready: ready, stop: stop)
            defer { if child.isRunning { child.terminate() } }
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while !FileManager.default.fileExists(atPath: ready.path), child.isRunning, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(FileManager.default.fileExists(atPath: ready.path))
            await expectBusy { try await exclusive.openOwnedContainer(for: locator, registration: registration) }
            if mode == "exclusive" {
                await expectBusy { try await ordinary.openOwnedContainer(for: locator, registration: registration) }
            }
            child.terminate()
            try await waitForExit(child)
            let reopened = try await exclusive.openOwnedContainer(for: locator, registration: registration)
            await reopened.container.shutdown()
            try await reopened.release()
        }
    }

    @Test("Concurrent retirement waits for OS close completion before reporting release")
    func concurrentRetirementWaitsForCompletion() async throws {
        let root = temporaryRoot()
        defer { removeFixture(root) }
        let locator = try DesignDatabaseLocator(namespace: "authority", segments: ["retirement"])
        let provider = try XcircuiteManagedLocalSQLiteContainerProvider(rootDirectory: root)
        let observation = Mutex((entered: false, permit: false, secondStarted: false, secondFinished: false, count: 0))
        let lease = try XcircuiteManagedLocalSQLiteBackingLease(rootDirectory: root, locator: locator,
            databaseURL: provider.databaseURL(for: locator), mode: .exclusive, retireDescriptor: { descriptor in
                observation.withLock { $0.entered = true }
                let deadline = ContinuousClock.now.advanced(by: .seconds(3))
                while !observation.withLock({ $0.permit }), ContinuousClock.now < deadline { usleep(1_000) }
                let result = Darwin.close(descriptor)
                observation.withLock { $0.count += 1 }
                return result
            })
        let first = Task { try await lease.release() }
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !observation.withLock({ $0.entered }), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        #expect(observation.withLock { $0.entered })
        let second = Task {
            observation.withLock { $0.secondStarted = true }
            try await lease.release()
            observation.withLock { $0.secondFinished = true }
        }
        while !observation.withLock({ $0.secondStarted }), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        #expect(observation.withLock { $0.secondStarted })
        try await Task.sleep(for: .milliseconds(20))
        #expect(!observation.withLock { $0.secondFinished })
        observation.withLock { $0.permit = true }
        try await first.value
        try await second.value
        #expect(observation.withLock { $0.count } == 3)
        let exclusive = try XcircuiteManagedLocalSQLiteMaintenanceContainerProvider(rootDirectory: root)
        let reopened = try await exclusive.openOwnedContainer(for: locator, registration: registration())
        await reopened.container.shutdown()
        try await reopened.release()
    }

    @Test("Failed descriptor retirement remains the same failure on retry without another close")
    func failedRetirementRemembersOutcome() async throws {
        let root = temporaryRoot()
        defer { removeFixture(root) }
        let locator = try DesignDatabaseLocator(namespace: "authority", segments: ["retirement-failure"])
        let provider = try XcircuiteManagedLocalSQLiteContainerProvider(rootDirectory: root)
        let count = Mutex(0)
        let lease = try XcircuiteManagedLocalSQLiteBackingLease(rootDirectory: root, locator: locator,
            databaseURL: provider.databaseURL(for: locator), mode: .exclusive, retireDescriptor: { descriptor in
                _ = Darwin.close(descriptor)
                count.withLock { $0 += 1 }
                errno = EIO
                return -1
            })
        let expected = DesignDatabaseRuntimeError.containerProviderFailed(reason: "Managed backing lease cleanup failed: [5, 5, 5]")
        await #expect(throws: expected) { try await lease.release() }
        #expect(count.withLock { $0 } == 3)
        await #expect(throws: expected) { try await lease.release() }
        #expect(count.withLock { $0 } == 3)
    }

    private func registration() throws -> DesignDatabaseRuntimeRegistrationBundle {
        try DesignDatabaseRuntimeRegistrationBuilder().build(schemaVersion: Schema.Version(1, 0, 0), contributions: [])
    }

    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("sqlite-authority-\(UUID().uuidString)", isDirectory: true)
    }

    private func removeFixture(_ root: URL) {
        do { try FileManager.default.removeItem(at: root) }
        catch { Issue.record("Authority fixture cleanup failed: \(error)") }
    }

    private func expectBusy(_ operation: () async throws -> any DesignDatabaseRuntimeOwnedContainer) async {
        do {
            let resource = try await operation()
            await resource.container.shutdown()
            try await resource.release()
            Issue.record("A conflicting participating open must not acquire a container.")
        } catch DesignDatabaseRuntimeError.containerProviderFailed(let reason) {
            #expect(reason.contains("backingBusy"))
        } catch { Issue.record("Unexpected authority conflict failure: \(error)") }
    }

    private func expectProviderFailure(_ operation: () async throws -> any DesignDatabaseRuntimeOwnedContainer) async {
        do {
            let resource = try await operation()
            await resource.container.shutdown()
            try await resource.release()
            Issue.record("An unsafe backing must not acquire a container.")
        } catch DesignDatabaseRuntimeError.containerProviderFailed { }
        catch { Issue.record("Unexpected unsafe-backing failure: \(error)") }
    }

    private func worker(script: URL, sidecar: String, mode: String, ready: URL, stop: URL) throws -> Process {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        child.arguments = [script.path, sidecar, mode, ready.path, stop.path]
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        try child.run()
        return child
    }

    private func waitForExit(_ process: Process) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while process.isRunning, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        if process.isRunning {
            process.terminate()
            Issue.record("Authority child exceeded its bounded lifetime.")
        }
    }
}

private struct ManagedAuthorityTestAuthorizer: DesignDatabaseAuthorizing {
    func authorizeRequestedGrants(_ grants: DesignDatabaseAuthorizationGrantSet,
        for scope: DesignAuthorizationSubjectScopeID) async throws(DesignDatabaseError) -> DesignDatabaseAuthorizationGrantSet { grants }
    func authorize(_ grant: DesignDatabaseAuthorizationGrant,
        for scope: DesignAuthorizationSubjectScopeID) async throws(DesignDatabaseError) {}
}
