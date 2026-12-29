import CircuiteFoundation
import CircuiteFoundationCrypto
import CircuitDesignDatabaseRuntimeAdapter
import CircuitDesignDatabaseSchema
import CoreSpiceIR
import CoreSpiceIO
import Database
import DesignDatabaseCore
import DesignDatabaseRuntime
import DesignFlowKernel
import Foundation
import Testing
import XcircuiteDatabaseProviders
import XcircuiteFlowCLISupport
@testable import Xcircuite

@Suite("Explicit parameter sweep")
struct XcircuiteParameterSweepRunnerTests {
    private static let resistance = XcircuiteCircuitParameterTarget(
        instanceName: "R1",
        parameterName: "r"
    )
    private static let author = FlowRunActor(kind: .agent, identifier: "test-agent")

    @Test("runs every point in request order and leaves main unchanged", .timeLimit(.minutes(1)))
    func runsPointsInRequestOrder() async throws {
        try await withFixture { fixture in
            let result = try await fixture.run([
                point("too-high", 1_500), point("base", 1_000), point("match", 1_250),
            ])
            let outcomes = result.record.outcomes
            #expect(result.record.status == .completed)
            #expect(outcomes.map(\.point.pointID) == ["too-high", "base", "match"])
            #expect(outcomes.map(\.status) == [.verificationRejected, .unchanged, .passed])
            #expect(result.record.author == Self.author)

            let rejected = try #require(outcomes.first)
            let rejection = try #require(rejected.verificationRejectionArtifact)
            _ = try await fixture.store.verifiedData(for: rejection)
            #expect(rejected.verificationEvidenceArtifact == nil)
            #expect(rejected.diagnostics.contains { $0.code.hasPrefix("LVS_") })

            let unchanged = outcomes[1]
            #expect(unchanged.childRunID == nil)
            #expect(unchanged.commitResult == nil)

            let passed = try #require(outcomes.last)
            let evidence = try #require(passed.verificationEvidenceArtifact)
            _ = try await fixture.store.verifiedData(for: evidence)

            var revisions = Set<DesignRevisionReference>()
            for (outcome, value) in [(rejected, 1_500.0), (passed, 1_250.0)] {
                guard case .committed(let receipt) = outcome.commitResult else {
                    Issue.record("The point \(outcome.point.pointID) was not committed.")
                    continue
                }
                revisions.insert(receipt.candidateRevision)
                #expect(receipt.baseRevision == fixture.base)
                #expect(try await resistance(
                    at: receipt.candidateRevision,
                    using: fixture.database.handle
                ) == value)
                let artifact = try #require(outcome.candidateNetlistArtifact)
                let netlist = try await fixture.store.verifiedData(for: artifact)
                let parsed = try await SPICEIO.parse(
                    String(decoding: netlist, as: UTF8.self),
                    fileName: "candidate.spice"
                ).get()
                let resistor = try #require(parsed.components.first { $0.name == "r1" })
                #expect(resistor.parameters["r"] == .numeric(value))
                let childRunID = try #require(outcome.childRunID)
                let child = try await fixture.store.loadRunLedger(runID: childRunID)
                #expect(child.runManifest.parentRunID == fixture.runID)
                #expect(child.runManifest.actor == Self.author)
            }
            #expect(revisions.count == 2)
            #expect(!revisions.contains(fixture.base))

            let retained = try JSONDecoder().decode(
                XcircuiteParameterSweepRecord.self,
                from: try await fixture.store.verifiedData(for: result.recordArtifact)
            )
            #expect(retained == result.record)
        }
    }

    @Test("stops after the first pass only when the author asks for it", .timeLimit(.minutes(1)))
    func stopsAfterFirstPass() async throws {
        try await withFixture { fixture in
            let result = try await fixture.run(
                [point("match", 1_250), point("later", 1_500)],
                completionRule: .stopAfterFirstPass
            )
            #expect(result.record.status == .stoppedAfterFirstPass)
            #expect(result.record.outcomes.map(\.status) == [.passed, .notRun])
            #expect(result.record.outcomes.last?.childRunID == nil)
        }
    }

    @Test("stops at a commit whose outcome is unknown", .timeLimit(.minutes(1)))
    func stopsAtUnknownCommitOutcome() async throws {
        try await withFixture { fixture in
            let result = try await fixture.run(
                [point("unknown", 1_250), point("later", 1_500)],
                using: UnknownOutcomeDatabaseHandle(base: fixture.database.handle)
            )
            #expect(result.record.status == .unresolved)
            #expect(result.record.outcomes.map(\.status) == [.unresolved, .notRun])
            let childRunID = try #require(result.record.outcomes.first?.childRunID)
            let child = try await fixture.store.loadRunLedger(runID: childRunID)
            #expect(child.runManifest.status == .blocked)
        }
    }

    @Test("rejects an invalid request before the first child run", .timeLimit(.minutes(1)))
    func rejectsInvalidRequestsBeforeAnyChildRun() async throws {
        try await withFixture { fixture in
            let valid = point("valid", 1_250)
            let absent = XcircuiteParameterSweepPoint(pointID: "absent", assignments: [
                XcircuiteParameterAssignment(
                    target: XcircuiteCircuitParameterTarget(
                        instanceName: "R9",
                        parameterName: "r"
                    ),
                    value: 1
                ),
            ])
            let repeated = XcircuiteParameterSweepPoint(
                pointID: "repeated",
                assignments: point("a", 1_000).assignments + point("b", 1_000).assignments
            )
            let empty = XcircuiteParameterSweepPoint(pointID: "empty", assignments: [])

            for (invalid, expected) in [
                (absent, XcircuiteSPICENumericParameterPatchError.instanceNotFound("r9")),
                (repeated, .duplicateTarget(instance: "r1", parameter: "r")),
                (empty, .emptyAssignmentSet),
            ] {
                let error = await #expect(throws: XcircuiteParameterSweepError.self) {
                    try await fixture.run([valid, invalid])
                }
                guard case .invalidPoint(let pointID, .netlistPatchFailed(let reason)) = error else {
                    Issue.record("Unexpected error for \(invalid.pointID): \(String(describing: error))")
                    continue
                }
                #expect(pointID == invalid.pointID)
                #expect(reason == expected)
            }

            let noPoints = await #expect(throws: XcircuiteParameterSweepError.self) {
                try await fixture.run([])
            }
            guard case .emptyPointList = noPoints else {
                Issue.record("Unexpected error: \(String(describing: noPoints))")
                return
            }
            let duplicate = await #expect(throws: XcircuiteParameterSweepError.self) {
                try await fixture.run([valid, point("valid", 1_500)])
            }
            guard case .duplicatePointID("valid") = duplicate else {
                Issue.record("Unexpected error: \(String(describing: duplicate))")
                return
            }
            let unrelated = await #expect(throws: XcircuiteParameterSweepError.self) {
                try await fixture.run([valid], source: fixture.layoutNetlist)
            }
            guard case .baseRevisionUnavailable(.sourceArtifactMismatch) = unrelated else {
                Issue.record("Unexpected error: \(String(describing: unrelated))")
                return
            }

            let runs = try await fixture.store.loadManifest().runs
            #expect(runs.map(\.runID) == [fixture.runID])
        }
    }

    @Test("runs the documented command against a standalone SQLite database", .timeLimit(.minutes(1)))
    func runsStandaloneCommand() async throws {
        try await withFixture { fixture in
            await close(fixture.database)
            let root = fixture.root
            let profile = try XcircuiteDatabaseProviderProfileID(rawValue: "sweep-sqlite")
            let mountID = try XcircuiteDatabaseMountID(rawValue: "parameter-sweep-design")
            let grants = DesignDatabaseAuthorizationGrantSet(
                [.read, .proposeCandidate, .inspectOwnOperationOutcome]
            )
            try await fixture.store.upsertDatabaseMount(XcircuiteDesignDatabaseMount(
                mountID: mountID, alias: XcircuiteDatabaseMountAlias(rawValue: "sweep-design"),
                providerProfileID: profile,
                availabilityReference: XcircuiteDesignDatabaseAvailabilityReference(
                    namespace: "tests", segments: ["parameter-sweep-candidate"]
                ),
                expectedDatabaseID: fixture.base.databaseID, requestedAuthorization: grants,
                requiredFeatureCapabilities: [], necessity: .required, cachePolicy: .providerOnly
            ))
            let host = try XcircuiteFlowCLIStandaloneDatabaseHostConfiguration(
                authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID(high: 901, low: 1),
                availableAuthorization: grants,
                artifactRootID: ArtifactRootID(rawValue: "parameter-sweep-root"),
                providerProfiles: [.init(
                    profileID: profile,
                    rootDirectoryPath: root.appending(path: "databases").path(percentEncoded: false)
                )]
            )
            let edit = try XcircuiteFlowCLIDatabaseEditContextRequest(
                targetMountID: mountID, baseRevision: fixture.base,
                operationID: DesignDatabaseOperationID(rawValue: "standalone-sweep"),
                editBudget: XcircuiteDesignEditBudget(
                    maximumPayloadByteCount: 1_048_576, maximumPrimitiveMutationCount: 8,
                    maximumValidationWorkUnitCount: 4_096
                ),
                resolutionBudget: XcircuiteDependencyResolutionBudget(),
                resolvedAt: ExecutionTimestamp(secondsSinceUnixEpoch: 1_700_000_000)
            )
            func write(_ data: Data, _ name: String) throws -> String {
                let file = root.appending(path: name)
                try data.write(to: file, options: .atomic)
                return file.path(percentEncoded: false)
            }
            // Written by hand, as an author without any Xcircuite generator would.
            let sweep = Data(#"""
            {
              "schemaVersion": 1,
              "author": {"kind": "agent", "identifier": "test-agent"},
              "completionRule": "run-all",
              "points": [
                {"pointID": "match", "assignments": [
                  {"target": {"instanceName": "R1", "parameterName": "r"}, "value": 1250}
                ]}
              ]
            }
            """#.utf8)
            let hostPath = try write(JSONEncoder().encode(host), "host.json")
            let common = [
                "--project-root", root.path(percentEncoded: false),
                "--database-host-config", hostPath,
            ]
            let output = try await XcircuiteFlowCLICommand.run(
                arguments: ["run-parameter-sweep"] + common + [
                    "--run-id", fixture.runID,
                    "--sweep", try write(sweep, "sweep.json"),
                    "--source-netlist-artifact-id", fixture.source.logicalID,
                    "--edit-context-request", try write(JSONEncoder().encode(edit), "edit.json"),
                    "--runtime-config",
                    try write(JSONEncoder().encode(fixture.runtimeSpec), "runtime.json"),
                ]
            )
            let result = try JSONDecoder().decode(
                XcircuiteParameterSweepResult.self,
                from: Data(output.utf8)
            )
            #expect(result.record.baseRevision == fixture.base)
            #expect(result.record.outcomes.map(\.status) == [.passed])
            _ = try await fixture.store.verifiedData(for: result.recordArtifact)
            let opened = try await XcircuiteFlowCLICommand.run(
                arguments: ["open-database-mount"] + common + [
                    "--request",
                    try write(
                        JSONEncoder().encode(
                            XcircuiteFlowCLIDatabaseOpenRequest(targetMountID: mountID)
                        ),
                        "open.json"
                    ),
                ]
            )
            let current = try JSONDecoder().decode(
                XcircuiteFlowCLIDatabaseOpenOutput.self,
                from: Data(opened.utf8)
            )
            #expect(current.exactMainRevision == fixture.base)
        }
    }

    @Test("compares a point with the base without rounding")
    func comparesExactBaseValues() async throws {
        try await withFixture { fixture in
            var netlist = Netlist()
            try netlist.addInstance(
                name: "R1", typeName: "resistor", nodes: ["in", "0"],
                parameters: [
                    "r": .real(1_000), "m": .integer(2),
                    "large": .integer(9_007_199_254_740_993),
                ]
            )
            let base = XcircuiteCircuitCandidateBase(
                state: try CircuitDatabaseState(
                    circuitID: "exact-base",
                    sourceArtifact: fixture.source.reference,
                    circuit: netlist.build()
                ),
                netlistContent: Data(),
                fileName: nil
            )
            func assignment(_ name: String, _ value: Double) -> XcircuiteParameterAssignment {
                XcircuiteParameterAssignment(
                    target: XcircuiteCircuitParameterTarget(
                        instanceName: "R1",
                        parameterName: name
                    ),
                    value: value
                )
            }
            let r = assignment("r", 1_000)
            #expect(base.matches([r, assignment("m", 2)]))
            #expect(!base.matches([r, assignment("m", 2.5)]))
            #expect(!base.matches([r, assignment("m", 3)]))
            #expect(!base.matches([assignment("large", 9_007_199_254_740_992)]))
            #expect(!base.matches([r, assignment("absent", 0)]))
        }
    }

    private func point(_ pointID: String, _ value: Double) -> XcircuiteParameterSweepPoint {
        XcircuiteParameterSweepPoint(pointID: pointID, assignments: [
            XcircuiteParameterAssignment(target: Self.resistance, value: value),
        ])
    }

    /// Runs `body` with a seeded database, then checks that main still names the base.
    private func withFixture(_ body: (Fixture) async throws -> Void) async throws {
        let root = try makeTemporaryRoot()
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "parameter-sweep"
        try await prepareTestRun(runID: runID, store: store)
        let source = try await persistSourceNetlist(runID: runID, store: store)
        let layout = try await persistLayoutNetlist(
            runID: runID,
            store: store,
            content: Self.acceptedLayoutNetlist
        )
        let database = try await makeDatabase(root: root)
        do {
            let base = try await seedCircuit(sourceArtifact: source.reference, database: database)
            try await body(Fixture(
                root: root,
                store: store,
                runID: runID,
                source: source,
                layoutNetlist: layout,
                database: database,
                base: base,
                editScope: try await makeEditScope(
                    baseRevision: base,
                    operationID: DesignDatabaseOperationID(rawValue: "sweep"),
                    database: database
                ),
                runtimeSpec: makeRuntimeSpec(layoutNetlistArtifact: layout)
            ))
            if await database.handle.close() == .closed {
                _ = await database.provider.close()
            }
        } catch {
            await close(database)
            throw error
        }
    }

    private struct Fixture {
        let root: URL
        let store: XcircuiteWorkspaceStore
        let runID: String
        let source: FlowArtifactBinding
        let layoutNetlist: FlowArtifactBinding
        let database: ParameterSweepTestDatabase
        let base: DesignRevisionReference
        let editScope: XcircuiteDesignEditScope
        let runtimeSpec: XcircuiteFlowRuntimeSpec

        /// Runs a sweep and checks that main still names the base revision.
        func run(
            _ points: [XcircuiteParameterSweepPoint],
            completionRule: XcircuiteParameterSweepCompletionRule = .runAll,
            source: FlowArtifactBinding? = nil,
            using handle: (any DesignDatabaseHandle)? = nil
        ) async throws -> XcircuiteParameterSweepResult {
            let result = try await XcircuiteParameterSweepRunner(workspaceStore: store).run(
                XcircuiteParameterSweepRequest(
                    runID: runID,
                    definition: XcircuiteParameterSweepDefinition(
                        author: XcircuiteParameterSweepRunnerTests.author,
                        points: points,
                        completionRule: completionRule
                    ),
                    sourceNetlistArtifact: source ?? self.source,
                    editScope: editScope,
                    runtimeSpec: runtimeSpec,
                    workspaceID: try FlowWorkspaceID(rawValue: "parameter-sweep-workspace")
                ),
                using: handle ?? database.handle
            )
            #expect(try await database.handle.resolve(.named(.main)) == base)
            return result
        }
    }

    private func makeDatabase(
        root: URL,
        namespace: String = "parameter-sweep-candidate"
    ) async throws -> ParameterSweepTestDatabase {
        let registration = try XcircuiteDesignDatabaseRegistrationBuilder()
            .build()
        let subjectScopeID = try DesignAuthorizationSubjectScopeID(
            high: 901,
            low: 1
        )
        let locator = try DesignDatabaseLocator(
            namespace: "tests",
            segments: [namespace]
        )
        let databaseID = try DesignDatabaseID(high: 901, low: 2)
        let genesisRevisionID = DesignRevisionID(high: 901, low: 3)
        let operationID = try DesignDatabaseOperationID(
            rawValue: "create-parameter-sweep-candidate"
        )
        let capabilities = try DesignCapabilitySet([])
        let genesis = try DesignDatabaseRuntimeGenesisRequest(
            locator: locator,
            databaseID: databaseID,
            genesisRevisionID: genesisRevisionID,
            authorizationSubjectScopeID: subjectScopeID,
            operationID: operationID,
            declaredFeatureCapabilities: capabilities,
            initialSchemaBundle: registration.designSchemaBundle,
            registrationDigest: registration.registrationDigest
        )
        let containerProvider = try XcircuiteManagedLocalSQLiteContainerProvider(
            rootDirectory: root.appending(
                path: "databases",
                directoryHint: .isDirectory
            )
        )
        let provider = DesignDatabaseRuntimeProvider(
            registration: registration,
            containerProvider: containerProvider,
            authorizationSubjectScopeID: subjectScopeID,
            creationRequestedAuthorization: DesignDatabaseAuthorizationGrantSet([
                .read,
                .proposeCandidate,
                .promoteReference,
                .inspectOwnOperationOutcome,
            ]),
            authorizer: ParameterSweepTestAuthorizer()
        )
        let handle = try await provider.create(
            DesignDatabaseCreateRequest(
                locator: locator,
                databaseID: databaseID,
                genesisRevisionID: genesisRevisionID,
                operationID: operationID,
                initialSchemaBundle: registration.designSchemaBundle,
                declaredFeatureCapabilities: capabilities,
                requestDigest: genesis.requestDigest
            )
        )
        return ParameterSweepTestDatabase(
            provider: provider,
            handle: handle
        )
    }

    private func seedCircuit(
        sourceArtifact: ArtifactReference,
        database: ParameterSweepTestDatabase
    ) async throws -> DesignRevisionReference {
        let state = try makeCircuitState(sourceArtifact: sourceArtifact)
        let genesis = database.handle.genesisRevision
        let snapshot = try await database.handle.openSnapshot(at: genesis)
        let plan: DesignMutationPlan
        do {
            plan = try CircuitDatabaseMutationPlanCompiler().compile(
                state,
                segmentID: DesignMutationPlanSegmentID(
                    rawValue: "seed-circuit"
                ),
                databaseID: database.handle.databaseID,
                baseRevision: genesis,
                designSchemaBundleDigest: snapshot.designSchemaBundleDigest,
                dependencyRootDigest: snapshot.dependencyRootDigest,
                semanticDependencyGraphDigest: snapshot
                    .semanticDependencyGraphDigest,
                sourceEvidenceDigest: try digest("seed-circuit-source")
            )
        } catch {
            _ = await snapshot.close()
            throw error
        }
        guard await snapshot.close() == .closed else {
            throw ParameterSweepTestTestError.snapshotCloseFailed
        }
        let operationID = try DesignDatabaseOperationID(
            rawValue: "seed-circuit"
        )
        let requestDigest = try DesignMutationPlanDigest.request(
            operationID: operationID,
            planDigest: plan.planDigest,
            using: SHA256ContentDigester()
        )
        let candidate: DesignRevisionReference
        switch try await database.handle.submit(DesignCommitSubmission(
            operationID: operationID,
            plan: plan,
            requestDigest: requestDigest
        )) {
        case .committed(let receipt):
            candidate = receipt.candidateRevision
        case .rejected(let rejection):
            throw ParameterSweepTestTestError.seedCommitFailed(
                String(describing: rejection)
            )
        case .outcomeUnknown:
            throw ParameterSweepTestTestError.seedCommitFailed(
                "outcome unknown"
            )
        }
        let promotionID = try DesignDatabaseOperationID(
            rawValue: "promote-seed-circuit"
        )
        let promotionDigest = try DesignReferenceUpdateDigest.request(
            operationID: promotionID,
            name: .main,
            expectedGeneration: 1,
            expectedRevision: genesis,
            desiredRevision: candidate,
            using: SHA256ContentDigester()
        )
        switch try await database.handle.compareAndSetReference(
            DesignReferenceUpdateRequest(
                operationID: promotionID,
                name: .main,
                expectedGeneration: 1,
                expectedRevision: genesis,
                desiredRevision: candidate,
                requestDigest: promotionDigest
            )
        ) {
        case .applied(let receipt):
            guard receipt.currentRevision == candidate else {
                throw ParameterSweepTestTestError.seedPromotionFailed
            }
        case .rejected, .outcomeUnknown:
            throw ParameterSweepTestTestError.seedPromotionFailed
        }
        return candidate
    }

    private func makeEditScope(
        baseRevision: DesignRevisionReference,
        operationID: DesignDatabaseOperationID,
        database: ParameterSweepTestDatabase
    ) async throws -> XcircuiteDesignEditScope {
        let snapshot = try await database.handle.openSnapshot(at: baseRevision)
        let scope: XcircuiteDesignEditScope
        do {
            scope = try XcircuiteDesignEditScope(
                targetMountID: XcircuiteDatabaseMountID(
                    rawValue: "parameter-sweep-design"
                ),
                databaseID: database.handle.databaseID,
                baseRevision: baseRevision,
                dependencyRootDigest: snapshot.dependencyRootDigest,
                semanticGraphDigest: snapshot.semanticDependencyGraphDigest,
                resolutionEvidenceDigest: try digest("resolution-evidence"),
                operationID: operationID,
                budget: XcircuiteDesignEditBudget(
                    maximumPayloadByteCount: 1_048_576,
                    maximumPrimitiveMutationCount: 8,
                    maximumValidationWorkUnitCount: 4_096
                )
            )
        } catch {
            _ = await snapshot.close()
            throw error
        }
        guard await snapshot.close() == .closed else {
            throw ParameterSweepTestTestError.snapshotCloseFailed
        }
        return scope
    }

    private func makeCircuitState(
        sourceArtifact: ArtifactReference
    ) throws -> CircuitDatabaseState {
        var netlist = Netlist()
        let voltageBranch = netlist.branch(name: "V1")
        try netlist.addInstance(
            name: "V1",
            typeName: "vsource",
            nodes: ["in", "0"],
            parameters: ["v": .real(1)],
            ownedBranches: [voltageBranch]
        )
        try netlist.addInstance(
            name: "R1",
            typeName: "resistor",
            nodes: ["in", "0"],
            parameters: ["r": .real(1_000)]
        )
        return try CircuitDatabaseState(
            circuitID: "parameter-sweep-circuit",
            sourceArtifact: sourceArtifact,
            circuit: netlist.build()
        )
    }

    private func persistSourceNetlist(
        runID: String,
        store: XcircuiteWorkspaceStore
    ) async throws -> FlowArtifactBinding {
        try await store.persistArtifact(
            content: Self.sourceNetlist,
            logicalID: "parameter-sweep-source-netlist",
            relativePath: ArtifactRelativePath(segments: [
                ".xcircuite", "runs", runID, "inputs", "source.spice",
            ]),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .netlist,
                format: .spice
            ),
            runID: runID,
            producer: nil,
            mode: .immutable
        )
    }

    private func persistLayoutNetlist(
        runID: String,
        store: XcircuiteWorkspaceStore,
        content: Data
    ) async throws -> FlowArtifactBinding {
        try await store.persistArtifact(
            content: content,
            logicalID: "parameter-sweep-layout-netlist",
            relativePath: ArtifactRelativePath(segments: [
                ".xcircuite", "runs", runID, "inputs", "layout.spice",
            ]),
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .netlist,
                format: .spice
            ),
            runID: runID,
            producer: nil,
            mode: .immutable
        )
    }

    private func resistance(
        at revision: DesignRevisionReference,
        using handle: any DesignDatabaseHandle
    ) async throws -> Double {
        let snapshot = try await handle.openSnapshot(at: revision)
        do {
            let state = try #require(
                try await CircuitDesignDatabaseSnapshotReader().readCircuit(
                    from: snapshot,
                    budget: CircuitDatabaseReadBudget()
                )
            )
            let circuit = try state.domainCircuit()
            let resistor = try #require(
                circuit.instances.first { $0.name == "R1" }
            )
            guard case .real(let value) = resistor.parameters["r"] else {
                throw ParameterSweepTestTestError.resistanceMissing
            }
            guard await snapshot.close() == .closed else {
                throw ParameterSweepTestTestError.snapshotCloseFailed
            }
            return value
        } catch {
            _ = await snapshot.close()
            throw error
        }
    }

    private func makeRuntimeSpec(
        layoutNetlistArtifact: FlowArtifactBinding? = nil
    ) -> XcircuiteFlowRuntimeSpec {
        XcircuiteFlowRuntimeSpec(executors: [
            .coreSpiceSimulation(.init(
                stageID: "simulation.core-spice",
                netlistInput: .path("netlist/candidate.spice"),
                expectations: [
                    SimulationMeasurementExpectation(
                        name: "vfinal",
                        target: 1,
                        tolerance: 0.000_001
                    ),
                ]
            )),
            .nativeLVS(.init(
                stageID: "signoff.lvs",
                layoutNetlistPath: layoutNetlistArtifact == nil
                    ? "netlist/candidate.spice"
                    : nil,
                layoutNetlistInput: layoutNetlistArtifact.map {
                    .artifact($0)
                },
                schematicNetlistPath: "netlist/candidate.spice",
                topCell: "top"
            )),
        ])
    }

    private func digest(_ value: String) throws -> ContentDigest {
        try SHA256ContentDigester().digest(data: Data(value.utf8))
    }

    private func close(_ database: ParameterSweepTestDatabase) async {
        #expect(await database.handle.close() == .closed)
        #expect(await database.provider.close() == .closed)
    }

    private func makeTemporaryRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteParameterSweepRunnerTests-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        return root
    }

    private func removeTemporaryRoot(_ root: URL) {
        guard FileManager.default.fileExists(atPath: root.path) else {
            return
        }
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove parameter sweep fixture: \(error)")
        }
    }

    private static let sourceNetlist = Data(
        """
        Exact parameter sweep candidate
        V1 in 0 dc 1
        R1 in 0 1k
        .op
        .meas op vfinal find V(in) at=0
        .end
        """.utf8
    )

    private static let acceptedLayoutNetlist = Data(
        """
        * Exact parameter sweep layout netlist
        .subckt top
        v1 in 0 DC 1.0
        r1 in 0 r=1.25k
        .ends top
        .end
        """.utf8
    )
}

private struct ParameterSweepTestDatabase: Sendable {
    let provider: DesignDatabaseRuntimeProvider
    let handle: any DesignDatabaseHandle
}

private enum ParameterSweepTestTestError: Error {
    case seedCommitFailed(String)
    case seedPromotionFailed
    case snapshotCloseFailed
    case resistanceMissing
}

private struct ParameterSweepTestAuthorizer: DesignDatabaseAuthorizing {
    func authorizeRequestedGrants(
        _ requestedGrants: DesignDatabaseAuthorizationGrantSet,
        for subjectScopeID: DesignAuthorizationSubjectScopeID
    ) async throws(DesignDatabaseError) -> DesignDatabaseAuthorizationGrantSet {
        try requireUnprivilegedContext()
        return requestedGrants
    }

    func authorize(
        _ grant: DesignDatabaseAuthorizationGrant,
        for subjectScopeID: DesignAuthorizationSubjectScopeID
    ) async throws(DesignDatabaseError) {
        try requireUnprivilegedContext()
    }

    private func requireUnprivilegedContext() throws(DesignDatabaseError) {
        guard RequestAuthorization.context.principal?.roles.contains(
            DesignDatabaseRuntimeStorageSecurity.administratorRole
        ) != true else {
            throw .corruption(
                "The public authorizer inherited the Runtime storage role."
            )
        }
    }
}

/// Forwards every read and withholds the outcome of every commit.
private struct UnknownOutcomeDatabaseHandle: DesignDatabaseHandle {
    let base: any DesignDatabaseHandle

    var databaseID: DesignDatabaseID { base.databaseID }
    var authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID { base.authorizationSubjectScopeID }
    var featureCapabilities: DesignCapabilitySet { base.featureCapabilities }
    var authorizationGrants: DesignDatabaseAuthorizationGrantSet { base.authorizationGrants }
    var genesisRevision: DesignRevisionReference { base.genesisRevision }

    func resolve(_ selector: DesignRevisionSelector) async throws(DesignDatabaseError) -> DesignRevisionReference {
        try await base.resolve(selector)
    }

    func openSnapshot(at revision: DesignRevisionReference) async throws(DesignDatabaseError) -> any DesignReadSnapshot {
        try await base.openSnapshot(at: revision)
    }

    func diff(_ request: DesignRevisionDiffRequest) async throws(DesignDatabaseError) -> DesignRevisionDiff {
        try await base.diff(request)
    }

    func assessDisjointMerge(_ request: DesignDisjointMergeRequest) async throws(DesignDatabaseError) -> DesignDisjointMergeAssessment {
        try await base.assessDisjointMerge(request)
    }

    func submit(_ submission: DesignCommitSubmission) async throws(DesignDatabaseError) -> DesignCommitResult {
        .outcomeUnknown(DesignCommitUnknown(
            operation: DesignDatabaseOperationReference(
                databaseID: databaseID,
                authorizationSubjectScopeID: authorizationSubjectScopeID,
                operationID: submission.operationID
            ),
            requestDigest: submission.requestDigest
        ))
    }

    func commitStatus(operation: DesignDatabaseOperationReference, requestDigest: ContentDigest) async throws(DesignDatabaseError) -> DesignCommitStatus {
        .outcomeUnknown(DesignCommitUnknown(
            operation: operation,
            requestDigest: requestDigest
        ))
    }

    func compareAndSetReference(_ request: DesignReferenceUpdateRequest) async throws(DesignDatabaseError) -> DesignReferenceUpdateResult {
        try await base.compareAndSetReference(request)
    }

    func referenceStatus(operation: DesignDatabaseOperationReference, requestDigest: ContentDigest) async throws(DesignDatabaseError) -> DesignReferenceUpdateStatus {
        try await base.referenceStatus(operation: operation, requestDigest: requestDigest)
    }

    func retain(_ request: DesignRevisionRetentionRequest) async throws(DesignDatabaseError) -> DesignRevisionRetentionSubmission {
        try await base.retain(request)
    }

    func releaseRetention(_ request: DesignRevisionRetentionReleaseRequest) async throws(DesignDatabaseError) -> DesignRevisionRetentionSubmission {
        try await base.releaseRetention(request)
    }

    func currentRetentionClaim(claimID: DesignRevisionRetentionID) async throws(DesignDatabaseError) -> DesignRevisionRetentionClaim? {
        try await base.currentRetentionClaim(claimID: claimID)
    }

    func retentionStatus(operation: DesignDatabaseOperationReference, requestDigest: ContentDigest) async throws(DesignDatabaseError) -> DesignRevisionRetentionStatus {
        try await base.retentionStatus(operation: operation, requestDigest: requestDigest)
    }

    func close() async -> DesignDatabaseTermination {
        await base.close()
    }
}
