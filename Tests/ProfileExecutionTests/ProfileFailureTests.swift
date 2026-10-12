import CoreSpice
import DesignFlowKernel
import Foundation
import STAEngine
import CoreSpiceIO
import PDKCore
import PDKProfileAdmission
import Testing
@testable import Xcircuite

private struct CorruptingProfileExecution: SPICENativeExecuting {
    let root: URL

    func execute(_ prepared: consuming PreparedNativeSPICESimulation, cancellation: CancellationToken)
        async throws(SPICENativeExecutionError) -> SPICENativeSimulationOutput {
        let output = try await SPICENativeSimulation().execute(consume prepared, cancellation: cancellation)
        do {
            let stage = root.appending(path: ".xcircuite/runs/profile-run/stages/simulation.profile")
            let paths = try FileManager.default.subpathsOfDirectory(atPath: stage.path)
            guard let path = paths.first(where: { $0.hasSuffix("profile-preparation.json") }) else { throw SPICENativeExecutionError.invalidOutput }
            try Data("Corrupted retained preparation".utf8).write(to: stage.appending(path: path))
        } catch let error as SPICENativeExecutionError { throw error }
        catch { throw .binding(error) }
        return output
    }
}

private struct RefusingProfileExecution: SPICENativeExecuting {
    func execute(_ prepared: consuming PreparedNativeSPICESimulation, cancellation: CancellationToken)
        async throws(SPICENativeExecutionError) -> SPICENativeSimulationOutput {
        throw .invalidOutput
    }
}

private struct RefusingTimingPreparation: STAExecutionPreparing {
    func prepare(_ request: STARequest, resources: STAExecutionResources) async throws(STAPreparationError) -> PreparedSTAExecution {
        throw .configurationMismatch
    }
}

@Suite(.timeLimit(.minutes(1)))
struct ProfileFailureTests {
    @Test(arguments: [false, true])
    func preparationCapacityPublishesOwnedContextBeforeDispatch(_ bytes: Bool) async throws {
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let settings = bytes ? ProfileSPICESettings(maximumTransformBytes: 1)
            : ProfileSPICESettings(maximumElements: 4)
        let stage = try await fixture.execute(fixture.request(settings: settings), executing: RefusingProfileExecution())
        #expect(stage.status == .blocked)
        #expect(stage.gates.first { $0.gateID == stage.stageID }?.status == .blocked)
        let failure = try await fixture.decode(ProfileExecutionFailure.self, stage: stage,
            logicalID: "profile-execution-failure")
        #expect(failure.phase == .preparation)
        let cause = try #require(failure.causes.last)
        #expect(cause.code == (bytes ? "SPICE_TRANSFORM_CAPACITY_EXCEEDED" : "SPICE_ELEMENT_CAPACITY_EXCEEDED"))
        let limit = try #require(cause.context["limit"].flatMap(UInt64.init))
        let requested = try #require(cause.context["requested"].flatMap(UInt64.init))
        #expect(requested > limit)
        if !bytes { #expect(cause.context["boundary"] == "parsedTransform") }
        #expect(!stage.artifacts.contains { ["profile-simulation-waveform", "profile-simulation-result"].contains($0.logicalID) })
    }

    @Test(arguments: [SPICESimulationCapacityError.Boundary.catalogAndRoutes, .parsedTransform, .loweredInstances, .loweredNodes])
    func elementCapacityKeepsItsBoundary(_ boundary: SPICESimulationCapacityError.Boundary) {
        let failure = ProfileExecutionFailure(stageID: "simulation.profile", phase: .preparation,
            error: SPICESimulationPreparationError.resource(SPICESimulationCapacityError.elements(
                boundary: boundary, limit: 4, requested: 5)))
        #expect(failure.causes == [.init("SPICE_RESOURCE_FAILED"),
            .init("SPICE_ELEMENT_CAPACITY_EXCEEDED", ["boundary": boundary.rawValue, "limit": "4", "requested": "5"])])
    }

    @Test func actualIntegrityFailureCannotPassStageGate() async throws {
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let stage = try await fixture.execute(fixture.request(), executing: CorruptingProfileExecution(root: fixture.root))
        #expect(stage.status == .failed)
        #expect(stage.gates.first { $0.gateID == stage.stageID }?.status == .failed)
        #expect(stage.gates.first { $0.gateID == "artifact-integrity" }?.status == .failed)
        let failure = try await fixture.decode(ProfileExecutionFailure.self, stage: stage, logicalID: "profile-execution-failure")
        #expect(failure.phase == .integrityVerification)
    }

    @Test func preparationRefusalsRetainDistinctTypedCauseContexts() async throws {
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let missing = ProfileSimulationRequest(profile: fixture.profile, circuit: fixture.circuit, routes: [], settings: .init())
        let source = try await fixture.execute(missing)
        let config = try await fixture.execute(fixture.request(expected: fixture.circuit.binding.reference.digest))
        #expect(source.status == .blocked && config.status == .blocked)
        #expect(source.diagnostics.first?.code == "SPICE_UNDECLARED_DEPENDENCY")
        #expect(config.diagnostics.first?.code == "PROFILE_PREPARATION_MISMATCH")
        let sourceFailure = try await failureJSON(source, fixture: fixture)
        let configFailure = try await failureJSON(config, fixture: fixture)
        #expect(sourceFailure["phase"] as? String == "preparation")
        #expect(configFailure["phase"] as? String == "preparation")
        let cause = try #require((sourceFailure["causes"] as? [[String: Any]])?.last)
        let context = try #require(cause["context"] as? [String: String])
        #expect(context["parent"] == "circuit" && context["path"] == "model.sp")
        #expect(source.artifacts.last?.reference != config.artifacts.last?.reference)
        let repeated = try await fixture.execute(fixture.request(expected: fixture.circuit.binding.reference.digest))
        #expect(repeated.artifacts.last?.reference == config.artifacts.last?.reference)
        _ = try await fixture.store.verifiedData(for: try #require(source.artifacts.last))
    }

    @Test func dispatchedFailureFailsStageGate() async throws {
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let stage = try await fixture.execute(fixture.request(), executing: RefusingProfileExecution())
        #expect(stage.status == .failed)
        #expect(stage.gates.first { $0.gateID == stage.stageID }?.status == .failed)
        #expect(stage.diagnostics.first?.code == "SPICE_NATIVE_INVALID_OUTPUT")
        let failure = try await failureJSON(stage, fixture: fixture)
        #expect(failure["phase"] as? String == "numericalExecution")
    }

    @Test func realNumericalBudgetFailureCarriesLimitContext() async throws {
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let stage = try await fixture.execute(fixture.request(settings: .init(maximumAcceptedSteps: 1)))
        #expect(stage.status == .failed)
        let failure = try await fixture.decode(ProfileExecutionFailure.self, stage: stage, logicalID: "profile-execution-failure")
        #expect(failure.phase == .numericalExecution)
        #expect(failure.causes.last?.code == "SPICE_EXECUTION_LIMIT_EXCEEDED")
        #expect(failure.causes.last?.context["resource"] == "acceptedSteps")
        #expect(failure.causes.last?.context["limit"] == "1")
    }

    @Test func frontendCapacityRemainsIndependentAndTyped() async throws {
        let settings = ProfileSPICESettings(maximumFrontendRetainedBytes: 1)
        #expect(settings.maximumTransformBytes == settings.maximumTemporaryBytes)
        #expect(try JSONDecoder().decode(ProfileSPICESettings.self, from: JSONEncoder().encode(settings)) == settings)
        #expect(throws: MOSResolutionFailure.invalidLimits) {
            _ = try ProfileSPICESettings(maximumFrontendRetainedBytes: 0).resolutionLimits()
        }
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let stage = try await fixture.execute(fixture.request(settings: settings))
        #expect(stage.status == .blocked)
        let failure = try await fixture.decode(ProfileExecutionFailure.self, stage: stage, logicalID: "profile-execution-failure")
        #expect(failure.phase == .preparation)
        #expect(failure.causes.last?.code == "MOS_RESOLUTION_LIMIT_EXCEEDED")
        #expect(failure.causes.last?.context["resource"] == "retainedBytes")
    }

    @Test func oversizedFrontendEnvelopeCannotRaiseResourceBudget() async throws {
        let settings = ProfileSPICESettings(maximumFrontendRetainedBytes: 134_217_728)
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let stage = try await fixture.execute(fixture.request(settings: settings))
        #expect(stage.status == .blocked)
        let failure = try await fixture.decode(ProfileExecutionFailure.self, stage: stage, logicalID: "profile-execution-failure")
        #expect(failure.phase == .preparation)
        #expect(failure.causes.last?.code == "SPICE_STORAGE_LIMIT")
    }

    @Test func failedEvidencePublicationPreservesPrimaryFailure() async throws {
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let directory = fixture.root.appending(path: ".xcircuite/runs/profile-run/stages/simulation.profile")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
        defer {
            do { try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path) }
            catch { Issue.record(error) }
        }
        do {
            let missing = ProfileSimulationRequest(profile: fixture.profile, circuit: fixture.circuit, routes: [], settings: .init())
            _ = try await fixture.execute(missing)
            Issue.record("Failure publication unexpectedly succeeded")
        } catch let error as ProfileFailurePublicationError {
            #expect(error.primary.phase == .preparation)
            #expect(error.primary.diagnostic.code == "SPICE_UNDECLARED_DEPENDENCY")
            #expect(error.publication.phase == .failurePersistence)
            #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "raw").path))
        }
    }

    @Test func timingUsesTheSameTypedFailurePublication() async throws {
        let fixture = try await ProfileTimingFixture.make(); defer { fixture.remove() }
        let input = fixture.root.appending(path: "request.json")
        try JSONEncoder().encode(fixture.request).write(to: input)
        let stage = try await ProfileSTAFlowStageExecutor(stageID: "sta.profile", requestInput: .path(input.path), preparing: RefusingTimingPreparation())
            .execute(stage: .init(stageID: "sta.profile", displayName: "Timing"), context: fixture.context)
        #expect(stage.status == .blocked && stage.diagnostics.first?.code == "STA_CONFIGURATION_MISMATCH")
        let binding = try #require(stage.artifacts.first { $0.logicalID == "profile-execution-failure" })
        let data = try await fixture.store.verifiedData(for: binding)
        let failure = try JSONDecoder().decode(ProfileExecutionFailure.self, from: data)
        #expect(failure.phase == .preparation)
        #expect(failure.diagnostic == stage.diagnostics.first)
    }

    @Test func failureSchemaAndDiagnosticProjectionRejectTampering() throws {
        let failure = ProfileExecutionFailure(stageID: "simulation.profile", phase: .preparation,
            error: SPICESimulationPreparationError.parser(SPICEExactSourceError.undeclaredDependency(parent: "circuit", path: "model.sp")))
        let data = try JSONEncoder().encode(failure)
        #expect(try JSONDecoder().decode(ProfileExecutionFailure.self, from: data) == failure)
        var value = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        value["schemaVersion"] = 2
        let obsolete = try JSONSerialization.data(withJSONObject: value)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(ProfileExecutionFailure.self, from: obsolete) }
        value["schemaVersion"] = 1
        value["causes"] = []
        let empty = try JSONSerialization.data(withJSONObject: value)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(ProfileExecutionFailure.self, from: empty) }
        value["causes"] = [["code": "SPICE_UNDECLARED_DEPENDENCY", "context": ["parent": "circuit", "path": "model.sp"]]]
        var diagnostic = try #require(value["diagnostic"] as? [String: Any])
        diagnostic["code"] = "PROFILE_IDENTITY_MISMATCH"
        value["diagnostic"] = diagnostic
        let mismatched = try JSONSerialization.data(withJSONObject: value)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(ProfileExecutionFailure.self, from: mismatched) }
    }

    @Test func matchingFailureRetainsTheAlreadyPublishedPreparation() async throws {
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let prepared = try await prepare(fixture)
        defer { prepared.resources.close() }
        let requirement = try PDKConsumerRequirement(stageID: "simulation.profile", requirementIDs: fixture.profile.requirementIDs,
            cornerIDs: fixture.profile.cornerIDs, configurationIdentity: "different-configuration", resources: prepared.resources)
        let projection = try projectPDKProfile(prepared.admitted, for: requirement, resources: prepared.resources)
        do {
            _ = try await ProfileExecutionArtifacts().match(prepared.observation, projection: projection,
                stageID: "simulation.profile", context: fixture.context, resources: prepared.resources)
            Issue.record("Mismatched configuration unexpectedly matched")
        } catch let failure as ProfileExecutionFailure {
            #expect(failure.phase == .consumptionMatching)
            #expect(failure.artifacts.count == 1 && failure.artifacts.first?.logicalID == "profile-preparation")
            let result = try await ProfileExecutionArtifacts().failure(stageID: "simulation.profile", error: failure,
                artifacts: [], dispatched: false, phase: .consumptionMatching, context: fixture.context)
            #expect(result.status == .blocked)
            let retained = try await fixture.decode(ProfilePreparationObservation.self, stage: result, logicalID: "profile-preparation")
            #expect(retained == prepared.observation)
        }
    }

    @Test func captureFailureRetainsEarlierVerifiedInputs() async throws {
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let prepared = try await prepare(fixture)
        defer { prepared.resources.close() }
        let directory = fixture.root.appending(path: ".xcircuite/runs/profile-run/stages/simulation.profile/inputs")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("Conflicting immutable input".utf8).write(to: directory.appending(path: "profile-input-1.bin"))
        do {
            _ = try await ProfileExecutionArtifacts().capture(prepared.admitted, profile: fixture.profile,
                stageID: "simulation.profile", context: fixture.context, resources: prepared.resources)
            Issue.record("Conflicting immutable capture unexpectedly succeeded")
        } catch let failure as ProfileExecutionFailure {
            #expect(failure.phase == .inputPersistence)
            #expect(failure.artifacts.count == 1)
            #expect(failure.artifacts.first?.reference == fixture.profile.definition.reference)
            let binding = try #require(failure.artifacts.first)
            _ = try await fixture.store.verifiedData(for: binding)
        }
    }

    @Test func unclassifiedLeafRemainsExplicitWithoutHidingKnownWrapper() throws {
        struct ProviderError: Error {}
        let failure = ProfileExecutionFailure(stageID: "simulation.profile", phase: .numericalExecution,
            error: SPICENativeExecutionError.numerical(ProviderError()))
        #expect(failure.diagnostic.code == "SPICE_NATIVE_NUMERICAL_FAILED")
        #expect(failure.causes.map(\.code) == ["SPICE_NATIVE_NUMERICAL_FAILED", "PROFILE_UNCLASSIFIED_CAUSE"])
        #expect(try JSONDecoder().decode(ProfileExecutionFailure.self, from: JSONEncoder().encode(failure)) == failure)
    }

    @Test func resolutionAndResourceFailuresRetainBothTypedCauses() throws {
        let failure = ProfileExecutionFailure(stageID: "simulation.profile", phase: .preparation,
            error: SPICESimulationPreparationError.resolution(.undefinedParameter(MOSSymbolID(17)),
                resourceCause: SPICESimulationResources.ResourceError.workLimit))
        #expect(failure.causes.map(\.code) == ["SPICE_RESOLUTION_FAILED", "MOS_RESOLUTION_UNDEFINED_PARAMETER",
            "SPICE_RESOLUTION_RESOURCE_FAILED", "SPICE_WORK_LIMIT"])
        #expect(failure.causes[1].context == ["symbol": "17"])
        #expect(failure.diagnostic.code == "SPICE_WORK_LIMIT")
        #expect(try JSONDecoder().decode(ProfileExecutionFailure.self, from: JSONEncoder().encode(failure)) == failure)
    }

    @Test func sourceNodeVoltageKeepsNodeAndEvaluatorFailure() {
        let failure = ProfileExecutionFailure(stageID: "simulation.profile", phase: .preparation,
            error: SPICESimulationPreparationError.nodeVoltage(.evaluation(nodeName: "out",
                cause: MOSResolutionFailure.undefinedParameter(MOSSymbolID(23)))))
        #expect(failure.causes.map(\.code) == ["SPICE_NODE_VOLTAGE_FAILED", "SPICE_NODE_VOLTAGE_EVALUATION_FAILED",
            "MOS_RESOLUTION_UNDEFINED_PARAMETER"])
        #expect(failure.causes[1].context == ["nodeName": "out"])
        #expect(failure.causes.last?.context == ["symbol": "23"])
        let mismatch = ProfileExecutionFailure(stageID: "simulation.profile", phase: .preparation,
            error: SPICENodeVoltageResolutionError.compiledIdentityMismatch)
        #expect(mismatch.diagnostic.code == "SPICE_NODE_VOLTAGE_COMPILED_IDENTITY_MISMATCH")
    }

    @Test func nativeMOSAndFreshResolutionFailuresRemainDistinct() {
        let classifier = ProfileExecutionFailureClassifier()
        #expect(classifier.causes(SPICENativePreparationError.mosPreparation(.workLimitExceeded)).map(\.code)
            == ["SPICE_NATIVE_MOS_PREPARATION_FAILED", "MOS_PREPARATION_WORK_LIMIT_EXCEEDED"])
        #expect(classifier.causes(SPICENativeExecutionError.mosPreparation(.cancelled)).map(\.code)
            == ["SPICE_NATIVE_MOS_PREPARATION_FAILED", "MOS_PREPARATION_CANCELLED"])
        #expect(classifier.causes(SPICENativePreparationError.mosBinding(.terminalInitialConditionsConflict)).map(\.code)
            == ["SPICE_NATIVE_MOS_BINDING_FAILED", "MOS_BINDING_TERMINAL_INITIAL_CONDITIONS_CONFLICT"])
        let required = classifier.causes(AnalysisError.requiresFreshMOSResolution(instance: "M1"))
        #expect(required == [.init("SPICE_FRESH_MOS_RESOLUTION_REQUIRED", ["instance": "M1"])])
        let unsupported = classifier.causes(SPICENativeExecutionError.unsupportedCapability("Missing DC source"))
        #expect(unsupported == [.init("SPICE_NATIVE_UNSUPPORTED_CAPABILITY", ["capability": "Missing DC source"])])
    }

    private func prepare(_ fixture: ProfileFixture) async throws -> ProfileSPICEPreparation.Prepared {
        try await ProfileSPICEPreparation(projectRoot: fixture.root, workspaceSession: nil,
            preparing: SPICESimulationPreparer(), nativePreparing: SPICENativeSimulation())
            .prepare(fixture.request(), stageID: "simulation.profile")
    }

    private func failureJSON(_ stage: FlowStageResult, fixture: ProfileFixture) async throws -> [String: Any] {
        let binding = try #require(stage.artifacts.first { $0.logicalID == "profile-execution-failure" })
        let data = try await fixture.store.verifiedData(for: binding)
        let value = try JSONSerialization.jsonObject(with: data)
        return try #require(value as? [String: Any])
    }
}
