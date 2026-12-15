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

@Suite("Database-bound numeric repair candidate executor")
struct XcircuiteDatabaseNumericRepairCandidateExecutorTests {
    @Test("commits an exact circuit candidate without advancing main")
    func commitsExactCandidateWithoutAdvancingMain() async throws {
        let root = try makeTemporaryRoot()
        defer { removeTemporaryRoot(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "database-numeric-repair-candidate"
        _ = try await prepareTestRun(runID: runID, store: store)
        let source = try await persistSourceNetlist(
            runID: runID,
            store: store
        )
        let layoutNetlist = try await persistLayoutNetlist(
            runID: runID,
            store: store,
            content: Self.acceptedLayoutNetlist
        )
        let database = try await makeDatabase(root: root)
        let baseRevision = try await seedCircuit(
            sourceArtifact: source.reference,
            database: database
        )
        let editScope = try await makeEditScope(
            baseRevision: baseRevision,
            operationID: DesignDatabaseOperationID(
                rawValue: "numeric-repair-candidate-1"
            ),
            database: database
        )
        let runtimeSpec = makeRuntimeSpec(
            layoutNetlistArtifact: layoutNetlist
        )
        let operationRegistry = try runtimeSpec.makeOperationRegistry(
            mutationInputReader: store
        )
        let problem = makePlanningProblem(runID: runID)
        let candidate = XcircuiteParameterCandidate(
            candidateID: "candidate-1",
            runID: runID,
            problemID: problem.problemID,
            rank: 1,
            sourceActionID: "metric-search-1",
            sourceOperationID: "metric-driven-parameter-search",
            sourceObjectiveIDs: ["metric-vfinal"],
            assignments: [
                XcircuiteParameterAssignment(
                    name: "resistance",
                    value: 1_250,
                    unit: "ohm",
                    target: XcircuiteCircuitParameterTarget(
                        instanceName: "R1",
                        parameterName: "r"
                    )
                ),
            ],
            normalizedCost: 0.25,
            verificationGates: ["simulation-metric-gate"],
            rationale: "Apply one bounded exact parameter change."
        )
        let result = try await XcircuiteDatabaseNumericRepairCandidateExecutor(
            workspaceStore: store,
            operationRegistry: operationRegistry
        ).execute(
            XcircuiteDatabaseNumericRepairCandidateRequest(
                iterationIndex: 1,
                planningProblem: problem,
                parameterCandidate: candidate,
                editScope: editScope,
                sourceNetlistArtifact: source,
                lvsTopCell: "top",
                actor: FlowRunActor(kind: .system, identifier: "test")
            ),
            using: database.handle
        )

        guard case .committed(let receipt) = result.mutationExecution
            .commitExecution.commitResult else {
            Issue.record("The numeric repair candidate did not commit.")
            await close(database)
            return
        }
        #expect(receipt.baseRevision == baseRevision)
        #expect(receipt.candidateRevision != baseRevision)
        #expect(result.candidatePlan.schemaVersion == 2)
        #expect(result.candidatePlan.editScope == editScope)
        #expect(result.mutationArtifacts.revisionDiff != nil)
        #expect(
            try await database.handle.resolve(.named(.main)) == baseRevision
        )
        #expect(
            try await resistance(
                at: baseRevision,
                using: database.handle
            ) == 1_000
        )
        #expect(
            try await resistance(
                at: receipt.candidateRevision,
                using: database.handle
            ) == 1_250
        )
        let patchedNetlist = try await store.verifiedData(
            for: result.patchedNetlistArtifact
        )
        let patchedText = try #require(
            String(data: patchedNetlist, encoding: .utf8)
        )
        let parsedPatchedNetlist = try await SPICEIO.parse(
            patchedText,
            fileName: "numeric-repair-patched.spice"
        ).get()
        let patchedResistor = try #require(
            parsedPatchedNetlist.components.first { $0.name == "r1" }
        )
        #expect(patchedResistor.parameters["r"] == .numeric(1_250))
        #expect(result.patchedState.sourceArtifact == result.patchedNetlistArtifact.reference)

        let verification = try await XcircuiteCircuitCandidateVerifier(
            workspaceStore: store
        ).verify(
            XcircuiteCircuitCandidateVerificationRequest(
                candidate: result,
                runtimeSpec: runtimeSpec,
                workspaceID: try FlowWorkspaceID(
                    rawValue: "numeric-repair-workspace"
                ),
                actor: FlowRunActor(kind: .system, identifier: "test"),
                allowExistingRun: true
            )
        )
        guard case .accepted(let accepted) = verification else {
            let rejectionSummary: String
            if case .rejected(let rejection) = verification {
                let stages = rejection.stageResults.map { stage in
                    let diagnostics = stage.diagnostics.map(\.code).joined(separator: ",")
                    return "\(stage.stageID)=\(stage.status)[\(diagnostics)]"
                }
                rejectionSummary = "flowStatus=\(rejection.flowStatus), dispatcherError=\(rejection.dispatcherError), stages=\(stages)"
            } else {
                rejectionSummary = "unknown verification outcome"
            }
            Issue.record(
                "The exact candidate verification was rejected: \(rejectionSummary)"
            )
            await close(database)
            return
        }
        #expect(accepted.dispatchResult.flowResult.status == .succeeded)
        #expect(
            accepted.dispatchResult.flowResult.stages.map(\.stageID)
                == ["simulation.core-spice", "signoff.lvs"]
        )
        #expect(
            accepted.dispatchResult.evidenceBinding.baseRevision
                == receipt.baseRevision
        )
        #expect(
            accepted.dispatchResult.evidenceBinding.candidateRevision
                == receipt.candidateRevision
        )
        #expect(
            accepted.dispatchResult.evidenceBinding.semanticGraphDigest
                == editScope.semanticGraphDigest
        )
        #expect(
            accepted.dispatchResult.evidenceBinding.resolutionEvidenceDigest
                == editScope.resolutionEvidenceDigest
        )

        await close(database)
    }

    @Test("terminalizes a child run when exact parameter ownership is missing")
    func terminalizesChildRunForMissingExactTarget() async throws {
        let root = try makeTemporaryRoot()
        defer { removeTemporaryRoot(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let parentRunID = "database-numeric-repair-missing-target"
        _ = try await prepareTestRun(runID: parentRunID, store: store)
        let source = try await persistSourceNetlist(
            runID: parentRunID,
            store: store
        )
        let database = try await makeDatabase(root: root)
        let baseRevision = try await seedCircuit(
            sourceArtifact: source.reference,
            database: database
        )
        let parentOperationID = try DesignDatabaseOperationID(
            rawValue: "numeric-repair-parent"
        )
        let editScope = try await makeEditScope(
            baseRevision: baseRevision,
            operationID: parentOperationID,
            database: database
        )
        let problem = makeSearchPlanningProblem(runID: parentRunID)
        let artifactStore = XcircuitePlanningArtifactStore(
            workspaceStore: store
        )
        let generated = XcircuiteParameterCandidateGenerator(
            workspaceStore: store,
            artifactStore: artifactStore
        ).makeParameterCandidates(
            problem: problem,
            maxCandidates: 1
        )
        let sourceCandidate = try #require(generated.candidates.first)
        let childRunID = try expectedChildRunID(
            parentRunID: parentRunID,
            parentOperationID: parentOperationID,
            sourceCandidateID: sourceCandidate.candidateID,
            iterationIndex: 1
        )

        do {
            _ = try await XcircuiteDatabaseNumericRepairLoopRunner(
                workspaceStore: store,
                artifactStore: artifactStore
            ).run(
                XcircuiteDatabaseNumericRepairLoopRequest(
                    planningProblem: problem,
                    sourceNetlistArtifact: source,
                    editScope: editScope,
                    runtimeSpec: makeRuntimeSpec(),
                    workspaceID: try FlowWorkspaceID(
                        rawValue: "numeric-repair-workspace"
                    ),
                    actor: FlowRunActor(kind: .system, identifier: "test"),
                    maximumCandidateCount: 1,
                    maximumIterationCount: 1
                ),
                using: database.handle
            )
            Issue.record("The unbound parameter candidate was accepted.")
        } catch XcircuiteDatabaseNumericRepairLoopError.candidateExecutionFailed(
            let iterationIndex,
            let error
        ) {
            #expect(iterationIndex == 1)
            #expect(
                error == .netlistPatchFailed(
                    .missingExactTarget(assignmentName: "resistance")
                )
            )
        } catch {
            await close(database)
            throw error
        }

        let childLedger = try await store.loadRunLedger(runID: childRunID)
        #expect(childLedger.runManifest.parentRunID == parentRunID)
        #expect(childLedger.runManifest.status == .failed)
        #expect(childLedger.stages.count == 1)
        #expect(childLedger.stages.first?.stageID == "candidate.preparation")
        #expect(childLedger.stages.first?.status == .failed)
        #expect(
            childLedger.stages.first?.diagnostics.map(\.code)
                == ["candidate-preparation-failed"]
        )
        #expect(
            try await database.handle.resolve(.named(.main)) == baseRevision
        )

        await close(database)
    }

    @Test("persists a typed rejection when common LVS verification fails")
    func rejectsCandidateForMismatchedIndependentLayoutNetlist() async throws {
        let root = try makeTemporaryRoot()
        defer { removeTemporaryRoot(root) }

        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "database-numeric-repair-verification-rejection"
        _ = try await prepareTestRun(runID: runID, store: store)
        let source = try await persistSourceNetlist(
            runID: runID,
            store: store
        )
        let layoutNetlist = try await persistLayoutNetlist(
            runID: runID,
            store: store,
            content: Self.mismatchedLayoutNetlist
        )
        let database = try await makeDatabase(
            root: root,
            namespace: "numeric-repair-verification-rejection"
        )
        let baseRevision = try await seedCircuit(
            sourceArtifact: source.reference,
            database: database
        )
        let editScope = try await makeEditScope(
            baseRevision: baseRevision,
            operationID: DesignDatabaseOperationID(
                rawValue: "numeric-repair-rejected-candidate-1"
            ),
            database: database
        )
        let runtimeSpec = makeRuntimeSpec(
            layoutNetlistArtifact: layoutNetlist
        )
        let operationRegistry = try runtimeSpec.makeOperationRegistry(
            mutationInputReader: store
        )
        let problem = makePlanningProblem(runID: runID)
        let candidate = makeParameterCandidate(
            runID: runID,
            problemID: problem.problemID
        )
        let candidateResult = try await
            XcircuiteDatabaseNumericRepairCandidateExecutor(
                workspaceStore: store,
                operationRegistry: operationRegistry
            ).execute(
                XcircuiteDatabaseNumericRepairCandidateRequest(
                    iterationIndex: 1,
                    planningProblem: problem,
                    parameterCandidate: candidate,
                    editScope: editScope,
                    sourceNetlistArtifact: source,
                    lvsTopCell: "top",
                    actor: FlowRunActor(kind: .system, identifier: "test")
                ),
                using: database.handle
            )

        let verification = try await XcircuiteCircuitCandidateVerifier(
            workspaceStore: store
        ).verify(
            XcircuiteCircuitCandidateVerificationRequest(
                candidate: candidateResult,
                runtimeSpec: runtimeSpec,
                workspaceID: try FlowWorkspaceID(
                    rawValue: "numeric-repair-workspace"
                ),
                actor: FlowRunActor(kind: .system, identifier: "test"),
                allowExistingRun: true
            )
        )
        guard case .rejected(let rejection) = verification else {
            Issue.record("The mismatched independent layout netlist was accepted.")
            await close(database)
            return
        }
        #expect(rejection.flowStatus == .failed)
        #expect(
            rejection.stageResults.map(\.stageID)
                == ["simulation.core-spice", "signoff.lvs"]
        )
        #expect(
            rejection.stageResults.last?.diagnostics.contains {
                $0.code.hasPrefix("LVS_")
            } == true
        )
        _ = try await store.verifiedData(for: rejection.rejectionArtifact)
        #expect(
            try await database.handle.resolve(.named(.main)) == baseRevision
        )

        await close(database)
    }

    @Test("standalone repair selects an exact SQLite change and preserves main",
          .timeLimit(.minutes(1)), arguments: [1_000.0, 1_250.0])
    func standaloneRepairPreservesMain(nominal: Double) async throws {
        let matchesLayout = nominal == 1_250
        let root = try makeTemporaryRoot()
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "standalone-numeric-repair"
        try await prepareTestRun(runID: runID, store: store)
        let source = try await persistSourceNetlist(runID: runID, store: store)
        let layout = try await persistLayoutNetlist(
            runID: runID, store: store,
            content: matchesLayout ? Self.acceptedLayoutNetlist : Self.mismatchedLayoutNetlist
        )
        let database = try await makeDatabase(root: root)
        let base: DesignRevisionReference
        do {
            base = try await seedCircuit(sourceArtifact: source.reference, database: database)
        } catch {
            await close(database)
            throw error
        }
        await close(database)

        let profile = try XcircuiteDatabaseProviderProfileID(rawValue: "repair-sqlite")
        let mountID = try XcircuiteDatabaseMountID(rawValue: "numeric-repair-design")
        let grants = DesignDatabaseAuthorizationGrantSet([.read, .proposeCandidate, .inspectOwnOperationOutcome])
        let mount = try XcircuiteDesignDatabaseMount(
            mountID: mountID, alias: XcircuiteDatabaseMountAlias(rawValue: "repair-design"),
            providerProfileID: profile,
            availabilityReference: XcircuiteDesignDatabaseAvailabilityReference(
                namespace: "tests", segments: ["numeric-repair-candidate"]
            ),
            expectedDatabaseID: base.databaseID, requestedAuthorization: grants,
            requiredFeatureCapabilities: [], necessity: .required, cachePolicy: .providerOnly
        )
        try await store.upsertDatabaseMount(mount)
        let host = try XcircuiteFlowCLIStandaloneDatabaseHostConfiguration(
            authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID(high: 901, low: 1),
            availableAuthorization: grants,
            artifactRootID: ArtifactRootID(rawValue: "numeric-repair-root"),
            providerProfiles: [.init(
                profileID: profile, rootDirectoryPath: root.appending(path: "databases").path(percentEncoded: false)
            )]
        )
        let edit = try XcircuiteFlowCLIDatabaseEditContextRequest(
            targetMountID: mountID, baseRevision: base,
            operationID: DesignDatabaseOperationID(rawValue: "standalone-repair"),
            editBudget: XcircuiteDesignEditBudget(
                maximumPayloadByteCount: 1_048_576, maximumPrimitiveMutationCount: 8,
                maximumValidationWorkUnitCount: 4_096
            ),
            resolutionBudget: XcircuiteDependencyResolutionBudget(),
            resolvedAt: ExecutionTimestamp(secondsSinceUnixEpoch: 1_700_000_000)
        )
        let target = XcircuiteCircuitParameterTarget(instanceName: "R1", parameterName: "r")
        let problem = makeSearchPlanningProblem(runID: runID, target: target, nominal: nominal)
        let artifacts = XcircuitePlanningArtifactStore(workspaceStore: store)
        try await artifacts.persistPlanningProblem(problem, runID: runID, projectRoot: root)
        func write(_ value: some Encodable, _ name: String) throws -> String {
            let file = root.appending(path: name)
            let data = try JSONEncoder().encode(value)
            try data.write(to: file, options: .atomic)
            return file.path(percentEncoded: false)
        }
        let hostPath = try write(host, "host.json")
        let editPath = try write(edit, "edit.json")
        let runtimePath = try write(makeRuntimeSpec(layoutNetlistArtifact: layout), "runtime.json")
        let common = ["--project-root", root.path(percentEncoded: false), "--database-host-config", hostPath]
        let text = try await XcircuiteFlowCLICommand.run(arguments: ["run-numeric-repair-loop"] + common + [
            "--run-id", runID, "--source-netlist-artifact-id", source.logicalID,
            "--edit-context-request", editPath, "--runtime-config", runtimePath,
            "--max-candidates", "1", "--max-iterations", "1"
        ])
        let output = try JSONDecoder().decode(
            XcircuiteFlowCLIDatabaseNumericRepairLoopOutput.self, from: Data(text.utf8)
        )
        #expect(output.record.baseRevision == base)
        let setData = try await store.verifiedData(for: output.record.candidateSetArtifact)
        let selected = try JSONDecoder().decode([XcircuiteParameterCandidate].self, from: setData)
        #expect(selected.count == 1)
        let candidate = try #require(selected.first)
        let change = try #require(candidate.assignments.first)
        #expect(candidate.rank == 1)
        #expect(change.target == target)
        #expect(change.value != 1_000)
        #expect(output.record.iterations.count == 1)
        let iteration = try #require(output.record.iterations.first)
        guard case .committed(let receipt) = iteration.commitResult else {
            Issue.record("Missing candidate commit")
            return
        }
        #expect(receipt.baseRevision == base)
        #expect(receipt.candidateRevision != base)
        #expect(iteration.sourceCandidateID == candidate.candidateID)
        let patched = try await store.verifiedData(for: iteration.patchedNetlistArtifact)
        let parsed = try await SPICEIO.parse(String(decoding: patched, as: UTF8.self), fileName: "candidate.spice").get()
        let resistor = try #require(parsed.components.first { $0.name == "r1" })
        #expect(resistor.parameters["r"] == .numeric(change.value))
        _ = try await store.verifiedData(for: output.recordArtifact)
        let child = try await store.loadRunLedger(runID: iteration.childRunID)
        #expect(child.runManifest.parentRunID == runID)
        #expect(child.stages.map(\.stageID) == ["simulation.core-spice", "signoff.lvs"])
        if matchesLayout {
            #expect(change.value == nominal)
            #expect(output.record.status == .accepted)
            #expect(iteration.status == .accepted)
            let evidence = try #require(iteration.verificationEvidenceArtifact)
            _ = try await store.verifiedData(for: evidence)
            #expect(iteration.verificationRejectionArtifact == nil)
        } else {
            #expect(output.record.status == .exhausted)
            #expect(iteration.status == .verificationRejected)
            #expect(iteration.verificationEvidenceArtifact == nil)
            let rejection = try #require(iteration.verificationRejectionArtifact)
            _ = try await store.verifiedData(for: rejection)
            #expect(child.stages.last?.diagnostics.contains { $0.code.hasPrefix("LVS_") } == true)
        }
        let request = XcircuiteFlowCLIDatabaseOpenRequest(targetMountID: mountID)
        let openPath = try write(request, "open.json")
        let opened = try await XcircuiteFlowCLICommand.run(
            arguments: ["open-database-mount"] + common + ["--request", openPath]
        )
        let current = try JSONDecoder().decode(XcircuiteFlowCLIDatabaseOpenOutput.self, from: Data(opened.utf8))
        #expect(current.exactMainRevision == base)
    }


    @Test("only exact whole vectors can bypass patch validation")
    func exactParameterBaselineMatchesOnlyIdenticalVectors() async throws {
        let root = try makeTemporaryRoot()
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "numeric-comparison"
        try await prepareTestRun(runID: runID, store: store)
        let source = try await persistSourceNetlist(runID: runID, store: store)
        var netlist = Netlist()
        try netlist.addInstance(
            name: "R1", typeName: "resistor", nodes: ["in", "0"],
            parameters: ["r": .real(1_000), "m": .integer(2), "large": .integer(9_007_199_254_740_993)]
        )
        let state = try CircuitDatabaseState(
            circuitID: runID, sourceArtifact: source.reference, circuit: netlist.build()
        )
        let baseline = ExactParameterBaseline(state)
        func assignment(_ name: String, _ value: Double) -> XcircuiteParameterAssignment {
            XcircuiteParameterAssignment(
                name: name, value: value,
                target: XcircuiteCircuitParameterTarget(instanceName: "R1", parameterName: name)
            )
        }
        let r = assignment("r", 1_000)
        #expect(baseline.matches([r, assignment("m", 2)]))
        #expect(!baseline.matches([r, assignment("m", 2.5)]))
        #expect(!baseline.matches([r, assignment("m", 3)]))
        #expect(!baseline.matches([assignment("large", 9_007_199_254_740_992)]))
        #expect(!baseline.matches([r, r]))
        #expect(!baseline.matches([r, assignment("absent", 0)]))
        #expect(!baseline.matches([]))
    }

    @Test("selection refuses unchanged or unrelated input before creating children", .timeLimit(.minutes(1)))
    func refusesUnchangedAndUnrelatedInputs() async throws {
        let root = try makeTemporaryRoot()
        defer { removeTemporaryRoot(root) }
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        let runID = "numeric-selection"
        try await prepareTestRun(runID: runID, store: store)
        let source = try await persistSourceNetlist(runID: runID, store: store)
        let unrelated = try await persistLayoutNetlist(
            runID: runID, store: store, content: Self.mismatchedLayoutNetlist
        )
        let before = try await store.loadManifest()
        let database = try await makeDatabase(root: root)
        do {
            let base = try await seedCircuit(sourceArtifact: source.reference, database: database)
            let operation = try DesignDatabaseOperationID(rawValue: "selection")
            let scope = try await makeEditScope(baseRevision: base, operationID: operation, database: database)
            let target = XcircuiteCircuitParameterTarget(instanceName: "R1", parameterName: "r")
            let fixed = makeSearchPlanningProblem(runID: runID, target: target, bounds: 1_000...1_000)
            let runner = XcircuiteDatabaseNumericRepairLoopRunner(
                workspaceStore: store, artifactStore: XcircuitePlanningArtifactStore(workspaceStore: store)
            )
            let workspaceID = try FlowWorkspaceID(rawValue: "numeric-repair-workspace")
            for input in [source, unrelated] {
                let request = XcircuiteDatabaseNumericRepairLoopRequest(
                    planningProblem: fixed, sourceNetlistArtifact: input, editScope: scope,
                    runtimeSpec: makeRuntimeSpec(), workspaceID: workspaceID,
                    actor: FlowRunActor(kind: .system, identifier: "test")
                )
                do {
                    _ = try await runner.run(request, using: database.handle)
                    Issue.record("Unexpected numeric repair")
                } catch XcircuiteDatabaseNumericRepairLoopError.candidateGenerationProducedNoCandidates {
                    #expect(input == source)
                } catch XcircuiteDatabaseNumericRepairLoopError.candidateSelectionFailed(let failure) {
                    #expect(input == unrelated)
                    #expect(failure == .sourceArtifactMismatch)
                }
                let after = try await store.loadManifest()
                #expect(after.runs == before.runs)
                #expect(try await database.handle.resolve(.named(.main)) == base)
            }
        } catch {
            await close(database)
            throw error
        }
        await close(database)
    }

    private func makeDatabase(
        root: URL,
        namespace: String = "numeric-repair-candidate"
    ) async throws -> NumericRepairCandidateDatabase {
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
            rawValue: "create-numeric-repair-candidate"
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
            authorizer: NumericRepairCandidateAuthorizer()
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
        return NumericRepairCandidateDatabase(
            provider: provider,
            handle: handle
        )
    }

    private func seedCircuit(
        sourceArtifact: ArtifactReference,
        database: NumericRepairCandidateDatabase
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
            throw NumericRepairCandidateTestError.snapshotCloseFailed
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
            throw NumericRepairCandidateTestError.seedCommitFailed(
                String(describing: rejection)
            )
        case .outcomeUnknown:
            throw NumericRepairCandidateTestError.seedCommitFailed(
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
                throw NumericRepairCandidateTestError.seedPromotionFailed
            }
        case .rejected, .outcomeUnknown:
            throw NumericRepairCandidateTestError.seedPromotionFailed
        }
        return candidate
    }

    private func makeEditScope(
        baseRevision: DesignRevisionReference,
        operationID: DesignDatabaseOperationID,
        database: NumericRepairCandidateDatabase
    ) async throws -> XcircuiteDesignEditScope {
        let snapshot = try await database.handle.openSnapshot(at: baseRevision)
        let scope: XcircuiteDesignEditScope
        do {
            scope = try XcircuiteDesignEditScope(
                targetMountID: XcircuiteDatabaseMountID(
                    rawValue: "numeric-repair-design"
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
            throw NumericRepairCandidateTestError.snapshotCloseFailed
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
            circuitID: "numeric-repair-circuit",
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
            logicalID: "numeric-repair-source-netlist",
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
            logicalID: "numeric-repair-layout-netlist",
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
                throw NumericRepairCandidateTestError.resistanceMissing
            }
            guard await snapshot.close() == .closed else {
                throw NumericRepairCandidateTestError.snapshotCloseFailed
            }
            return value
        } catch {
            _ = await snapshot.close()
            throw error
        }
    }

    private func makePlanningProblem(
        runID: String
    ) -> XcircuiteCircuitPlanningProblem {
        XcircuiteCircuitPlanningProblem(
            problemID: "\(runID)-problem",
            runID: runID,
            sourceRefs: [
                XcircuitePlanningReference(
                    refID: "simulation-summary",
                    kind: "simulation-metric-report",
                    path: ".xcircuite/runs/\(runID)/planning/simulation.json",
                    artifactID: "simulation-summary"
                ),
            ],
            initialStateRefs: [
                XcircuitePlanningReference(
                    refID: "source-netlist-ref",
                    kind: "source-netlist",
                    path: ".xcircuite/runs/\(runID)/inputs/source.spice"
                ),
            ],
            objectives: [
                XcircuitePlanningObjective(
                    objectiveID: "metric-vfinal",
                    kind: "improve",
                    domain: "simulation",
                    priority: "error",
                    sourceRefIDs: ["simulation-summary"],
                    target: "measurement-within-tolerance",
                    currentValue: .scalar(1),
                    requiredValue: .scalar(0.889),
                    description: "Recover the exact candidate metric."
                ),
            ],
            constraints: [
                XcircuitePlanningConstraint(
                    constraintID: "metric-must-pass",
                    kind: "verification",
                    severity: "error",
                    description: "The candidate must pass verification.",
                    sourceRefIDs: ["simulation-summary"]
                ),
            ],
            actionDomainRefs: ["simulation-analysis"],
            candidateActions: [],
            costModel: XcircuitePlanningCostModel(
                strategy: "bounded-exact-repair",
                terms: []
            ),
            verificationGates: [
                XcircuitePlanningVerificationGate(
                    gateID: "simulation-metric-gate",
                    required: true,
                    description: "Verify the exact candidate revision."
                ),
            ],
            resumeContract: XcircuitePlanningResumeContract(
                mode: "exact-candidate",
                requiredArtifacts: [],
                blockedStates: ["candidate-rejected"]
            )
        )
    }

    private func makeParameterCandidate(
        runID: String,
        problemID: String
    ) -> XcircuiteParameterCandidate {
        XcircuiteParameterCandidate(
            candidateID: "candidate-1",
            runID: runID,
            problemID: problemID,
            rank: 1,
            sourceActionID: "metric-search-1",
            sourceOperationID: "metric-driven-parameter-search",
            sourceObjectiveIDs: ["metric-vfinal"],
            assignments: [
                XcircuiteParameterAssignment(
                    name: "resistance",
                    value: 1_250,
                    unit: "ohm",
                    target: XcircuiteCircuitParameterTarget(
                        instanceName: "R1",
                        parameterName: "r"
                    )
                ),
            ],
            normalizedCost: 0.25,
            verificationGates: ["simulation-metric-gate"],
            rationale: "Apply one bounded exact parameter change."
        )
    }

    private func makeSearchPlanningProblem(
        runID: String,
        target: XcircuiteCircuitParameterTarget? = nil,
        nominal: Double = 1_000,
        bounds: ClosedRange<Double> = 500...1_500
    ) -> XcircuiteCircuitPlanningProblem {
        var problem = makePlanningProblem(runID: runID)
        problem.candidateActions = [
            XcircuitePlanningCandidateAction(
                actionID: "metric-search-1",
                domainID: "simulation-analysis",
                operationID: "metric-driven-parameter-search",
                maturity: "implemented",
                reason: "Generate a bounded candidate for exact verification.",
                sourceObjectiveIDs: ["metric-vfinal"],
                requiredInputRefs: ["source-netlist-ref"],
                verificationGates: ["simulation-metric-gate"],
                parameterHints: [
                    "parameterBounds": .parameterBounds([
                        XcircuiteParameterBound(
                            name: "resistance",
                            lowerBound: bounds.lowerBound,
                            upperBound: bounds.upperBound,
                            nominalValue: nominal,
                            step: 250,
                            unit: "ohm",
                            target: target
                        ),
                    ]),
                ]
            ),
        ]
        return problem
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

    private func expectedChildRunID(
        parentRunID: String,
        parentOperationID: DesignDatabaseOperationID,
        sourceCandidateID: String,
        iterationIndex: Int
    ) throws -> String {
        let content = Data(
            "\(parentRunID)|\(parentOperationID.rawValue)|\(sourceCandidateID)|\(iterationIndex)"
                .utf8
        )
        let identityDigest = try SHA256ContentDigester().digest(
            data: content,
            using: .sha256
        )
        return "numeric-repair-\(identityDigest.hexadecimalValue.prefix(40))-\(iterationIndex)"
    }

    private func digest(_ value: String) throws -> ContentDigest {
        try SHA256ContentDigester().digest(data: Data(value.utf8))
    }

    private func close(_ database: NumericRepairCandidateDatabase) async {
        #expect(await database.handle.close() == .closed)
        #expect(await database.provider.close() == .closed)
    }

    private func makeTemporaryRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteDatabaseNumericRepairCandidateExecutorTests-\(UUID().uuidString)",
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
            Issue.record("Failed to remove numeric repair fixture: \(error)")
        }
    }

    private static let sourceNetlist = Data(
        """
        Exact numeric repair candidate
        V1 in 0 dc 1
        R1 in 0 1k
        .op
        .meas op vfinal find V(in) at=0
        .end
        """.utf8
    )

    private static let acceptedLayoutNetlist = Data(
        """
        * Exact numeric repair layout netlist
        .subckt top
        v1 in 0 DC 1.0
        r1 in 0 r=1.25k
        .ends top
        .end
        """.utf8
    )

    private static let mismatchedLayoutNetlist = Data(
        """
        * Mismatched numeric repair layout netlist
        .subckt top
        v1 in 0 DC 1.0
        .ends top
        .end
        """.utf8
    )
}

private struct NumericRepairCandidateDatabase: Sendable {
    let provider: DesignDatabaseRuntimeProvider
    let handle: any DesignDatabaseHandle
}

private enum NumericRepairCandidateTestError: Error {
    case seedCommitFailed(String)
    case seedPromotionFailed
    case snapshotCloseFailed
    case resistanceMissing
}

private struct NumericRepairCandidateAuthorizer: DesignDatabaseAuthorizing {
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
