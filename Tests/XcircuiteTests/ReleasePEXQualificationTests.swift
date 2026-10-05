import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation
import PEXEngine
import Testing
import ToolQualification
@testable import Xcircuite

@Suite("Native PEX release qualification", .timeLimit(.minutes(2)))
struct ReleasePEXQualificationTests {
    @Test("actual native evidence preserves source producers and survives original input removal")
    func actualNativeEvidenceUsesRetainedAuthority() async throws {
        let fixture = try await fixture()
        defer { remove(fixture.root) }
        #expect(fixture.result.status == .success)
        #expect(fixture.rawEvidence.contains { $0.role == .input && $0.producer == nil })
        for url in fixture.originalInputs {
            try FileManager.default.removeItem(at: url)
        }
        try await validate(fixture)
    }

    @Test("the same actual image cannot borrow another law, profile, model, or calibration qualification")
    func actualNativeEvidenceRejectsDifferentNumericalScope() async throws {
        let fixture = try await fixture()
        defer { remove(fixture.root) }
        try await validate(fixture)
        var wrongLaw = fixture.scope
        wrongLaw.algorithmVersion = PEXElectricalModel.Law.singlePlaneCoplanarGroundV1.rawValue
        await rejects("native PEX executed law does not match the qualified algorithm and canonical IR") {
            try await validate(fixture, scope: wrongLaw)
        }
        var wrongProfileID = fixture.scope
        wrongProfileID.processProfileID = "another.profile"
        await rejects("native PEX qualification requires the exact process profile identity and reserved source view") {
            try await validate(fixture, scope: wrongProfileID)
        }
        var wrongProfileDigest = fixture.scope
        wrongProfileDigest.processProfileDigest = String(repeating: "f", count: 64)
        await rejects("native PEX qualification requires the exact process profile identity and reserved source view") {
            try await validate(fixture, scope: wrongProfileDigest)
        }
        let missingView = replacing(fixture.request, processProfile: .init(profileID: "analytic.profile"))
        await rejects("native PEX qualification requires the exact process profile identity and reserved source view") {
            try await validate(fixture, request: missingView)
        }
        var wrongDeckDigest = fixture.scope
        wrongDeckDigest.deckDigest = String(repeating: "e", count: 64)
        await rejects("native PEX qualification requires its exact retained rule-deck catalog") {
            try await validate(fixture, scope: wrongDeckDigest)
        }
        let otherProfile = try await persist(Data("another actual profile".utf8), name: "other-profile", fixture: fixture)
        var otherProfileScope = fixture.scope
        otherProfileScope.processProfileDigest = otherProfile.digest.hexadecimalValue
        await rejects("native PEX captured process profile does not match the qualified source bytes") {
            try await validate(fixture, scope: otherProfileScope, profile: otherProfile)
        }
        let model = try #require(fixture.technology.electricalModels?.first)
        let conductor = try #require(model.conductors.first)
        let wrongConductor = PEXConductorElectricalModel(
            layerName: conductor.layerName, bottomHeightMeters: conductor.bottomHeightMeters,
            thicknessMeters: conductor.thicknessMeters, resistivityOhmMeters: conductor.resistivityOhmMeters * 2,
            groundAreaFaradsPerSquareMeter: conductor.groundAreaFaradsPerSquareMeter,
            groundPerimeterFaradsPerMeter: conductor.groundPerimeterFaradsPerMeter,
            widthRange: conductor.widthRange, lengthRange: conductor.lengthRange
        )
        let wrongCoefficientModel = replacing(model, conductors: [wrongConductor])
        let foreignCalibrationBytes = Data("foreign calibration".utf8)
        let foreignCalibrationID = try ArtifactID(
            digest: SHA256ContentDigester().digest(data: foreignCalibrationBytes),
            byteCount: UInt64(foreignCalibrationBytes.count)
        )
        let wrongCalibrationModel = replacing(model, calibrations: [foreignCalibrationID])
        for (name, wrongModel) in [("wrong-coefficient", wrongCoefficientModel), ("wrong-calibration", wrongCalibrationModel)] {
            let catalog = replacing(fixture.technology, model: wrongModel)
            let deck = try await persist(JSONEncoder().encode(catalog), name: name, fixture: fixture)
            var wrongCatalogScope = fixture.scope
            wrongCatalogScope.deckDigest = deck.digest.hexadecimalValue
            await rejects("native PEX executed model is absent from the qualified rule-deck catalog") {
                try await validate(fixture, scope: wrongCatalogScope, deck: deck)
            }
        }
        let originalInput = try #require(fixture.request.nativeInput)
        let missingCalibrationRequest = replacing(fixture.request, nativeInput:
            try originalInput.replacingLocations(configurationURL: originalInput.configurationURL, calibrations: []))
        await rejects("native PEX model calibration identities do not exactly match declared and captured inputs") {
            try await validate(fixture, request: missingCalibrationRequest)
        }
        let output = try #require(fixture.rawEvidence.first { $0.kind.rawValue == PEXArtifactKind.processEvidence.foundationRawValue })
        let wrongProducer = try FlowArtifactBinding(
            logicalID: output.logicalID, reference: output.reference, availability: output.availability, producer: nil
        )
        let alteredRaw = fixture.rawEvidence.map { $0 == output ? wrongProducer : $0 }
        await rejects("PEX raw evidence must preserve each manifest reference and its actual producer") {
            try await validate(fixture, raw: alteredRaw)
        }
    }

    @Test("a requested subset preserves unused captured calibration authority")
    func subsetCanRetainParentCalibrations() async throws {
        let fixture = try await fixture(extraCalibration: true)
        defer { remove(fixture.root) }
        #expect(fixture.request.corners.count == 1)
        #expect(fixture.request.nativeInput?.calibrations.count == 2)
        #expect(fixture.technology.electricalModels?.first?.calibrationArtifacts.count == 1)
        for url in fixture.originalInputs { try FileManager.default.removeItem(at: url) }
        try await validate(fixture)
    }

    private func fixture(extraCalibration: Bool = false) async throws -> Fixture {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "xcircuite-release-pex-\(UUID().uuidString)"
        )
        let native = try NativePEXFlowFixture(root: root)
        let profileURL = root.appending(path: "process-profile.json")
        let profileBytes = Data("{\"profileID\":\"analytic.profile\"}".utf8)
        try profileBytes.write(to: profileURL)
        let original = native.request
        let originalNativeInput = try #require(original.nativeInput)
        var nativeInput = originalNativeInput
        var originals = [original.layoutURL, original.sourceNetlistURL, profileURL,
            originalNativeInput.configurationURL, native.calibrationURL]
        if extraCalibration {
            let unusedBytes = Data("retained parent-corner calibration".utf8)
            let unusedURL = root.appending(path: "unused-parent-calibration.bin")
            try unusedBytes.write(to: unusedURL)
            let unusedID = try ArtifactID(digest: SHA256ContentDigester().digest(data: unusedBytes),
                byteCount: UInt64(unusedBytes.count))
            nativeInput = try originalNativeInput.replacingLocations(
                configurationURL: originalNativeInput.configurationURL,
                calibrations: originalNativeInput.calibrations + [.init(artifactID: unusedID, url: unusedURL)]
            )
            originals.append(unusedURL)
        }
        let request = PEXRunRequest(
            layoutURL: original.layoutURL, layoutFormat: original.layoutFormat,
            sourceNetlistURL: original.sourceNetlistURL, sourceNetlistFormat: original.sourceNetlistFormat,
            topCell: original.topCell, corners: original.corners, technology: original.technology,
            nativeInput: nativeInput,
            processProfile: .init(profileID: "analytic.profile", primaryDeckPath: profileURL.path,
                requiredViewPaths: [PEXProcessProfileReference.qualificationProfileViewRole: profileURL.path]),
            backendSelection: original.backendSelection, options: original.options, workingDirectory: root
        )
        let result = try await DefaultPEXEngine.withDefaults().run(request)
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        var raw: [FlowArtifactBinding] = []
        for record in result.artifactManifest.artifacts {
            guard let reference = record.reference else { continue }
            let url = result.manifestURL.deletingLastPathComponent().appending(path: record.relativePath.stringValue)
            let binding = try await store.persistProjectArtifact(
                content: Data(contentsOf: url), logicalID: record.id.rawValue,
                relativePath: path("retained/\(record.id.rawValue).raw"), descriptor: record.descriptor,
                producer: record.producer, mode: .immutable
            )
            #expect(binding.reference == reference)
            raw.append(binding)
        }
        let manifest = try await store.persistProjectArtifact(
            content: Data(contentsOf: result.manifestURL), logicalID: "retained-pex-manifest",
            relativePath: path("retained/manifest.json"),
            descriptor: .init(role: .output, kind: .report, format: .json),
            producer: result.provenance.producer, mode: .immutable
        )
        raw.append(manifest)
        let profile = try await store.persistProjectArtifact(
            content: profileBytes, logicalID: "qualified-pex-profile", relativePath: path("qualified/profile.json"),
            descriptor: .init(role: .input, kind: .input, format: .json), mode: .immutable
        )
        let deckBytes = try JSONEncoder().encode(native.technology)
        let deck = try await store.persistProjectArtifact(
            content: deckBytes, logicalID: "qualified-pex-catalog", relativePath: path("qualified/catalog.json"),
            descriptor: .init(role: .input, kind: .input, format: .json), mode: .immutable
        )
        let producer = result.provenance.producer
        let scope = ToolQualificationScope(
            implementationID: producer.identifier, toolVersion: producer.version, binaryDigest: producer.build ?? "",
            algorithmVersion: PEXElectricalModel.Law.analyticalRectilinearV1.rawValue,
            processProfileID: "analytic.profile",
            processProfileDigest: try SHA256ContentDigester().digest(data: profileBytes).hexadecimalValue,
            deckDigest: deck.digest.hexadecimalValue
        )
        return Fixture(root: root, request: request, result: result, store: store, scope: scope,
            manifest: manifest, rawEvidence: raw, profile: profile, deck: deck,
            technology: native.technology, originalInputs: originals)
    }

    private func validate(
        _ fixture: Fixture, request: PEXRunRequest? = nil, scope: ToolQualificationScope? = nil,
        profile: FlowArtifactBinding? = nil, deck: FlowArtifactBinding? = nil, raw: [FlowArtifactBinding]? = nil
    ) async throws {
        try await ReleaseSignoffRawEvidenceValidator().validatePEX(
            fixture.result, request: request ?? fixture.request, qualificationScope: scope ?? fixture.scope,
            qualifiedProcessProfile: profile ?? fixture.profile, qualifiedRuleDeck: deck ?? fixture.deck,
            manifestArtifact: fixture.manifest, rawEvidence: raw ?? fixture.rawEvidence, reading: fixture.store
        )
    }

    private func rejects(_ message: String, _ operation: () async throws -> Void) async {
        do {
            try await operation()
            Issue.record("Expected release qualification rejection: \(message)")
        } catch let error as ReleaseSignoffEvidenceAssemblyError {
            #expect(error == .resultContractViolation(message))
        } catch {
            Issue.record("Unexpected rejection outside qualification admission: \(error)")
        }
    }

    private func persist(_ data: Data, name: String, fixture: Fixture) async throws -> FlowArtifactBinding {
        try await fixture.store.persistProjectArtifact(
            content: data, logicalID: name, relativePath: path("qualified/\(name).json"),
            descriptor: .init(role: .input, kind: .input, format: .json), mode: .immutable
        )
    }

    private func replacing(_ model: PEXElectricalModel, conductors: [PEXConductorElectricalModel]? = nil,
                           calibrations: [ArtifactID]? = nil) -> PEXElectricalModel {
        .init(law: model.law, coplanarScreening: model.coplanarScreening,
            processName: model.processName, cornerID: model.cornerID,
            temperatureKelvin: model.temperatureKelvin, voltageVolts: model.voltageVolts,
            parameters: model.parameters, referenceNodeName: model.referenceNodeName,
            calibrationArtifacts: calibrations ?? model.calibrationArtifacts,
            conductors: conductors ?? model.conductors, vias: model.vias, couplings: model.couplings)
    }

    private func replacing(_ technology: TechnologyIR, model: PEXElectricalModel) -> TechnologyIR {
        .init(processName: technology.processName, stack: technology.stack,
            logicalToPhysicalLayerMap: technology.logicalToPhysicalLayerMap, vias: technology.vias,
            defaultExtractionRules: technology.defaultExtractionRules,
            backendHints: technology.backendHints, electricalModels: [model])
    }

    private func replacing(_ request: PEXRunRequest, nativeInput: PEXNativeInputReference? = nil,
                           processProfile: PEXProcessProfileReference? = nil) -> PEXRunRequest {
        .init(layoutURL: request.layoutURL, layoutFormat: request.layoutFormat,
            sourceNetlistURL: request.sourceNetlistURL, sourceNetlistFormat: request.sourceNetlistFormat,
            topCell: request.topCell, corners: request.corners, technology: request.technology,
            technologyByCorner: request.technologyByCorner, nativeInput: nativeInput ?? request.nativeInput,
            processProfile: processProfile ?? request.processProfile,
            backendSelection: request.backendSelection, options: request.options, workingDirectory: request.workingDirectory,
            executionInputArtifacts: request.executionInputArtifacts)
    }

    private func path(_ value: String) throws -> ArtifactRelativePath {
        try .init(segments: value.split(separator: "/").map(String.init))
    }

    private func remove(_ root: URL) {
        do { try FileManager.default.removeItem(at: root) }
        catch { Issue.record("Failed to remove PEX qualification fixture: \(error)") }
    }

    private struct Fixture {
        let root: URL
        let request: PEXRunRequest
        let result: PEXRunResult
        let store: XcircuiteWorkspaceStore
        let scope: ToolQualificationScope
        let manifest: FlowArtifactBinding
        let rawEvidence: [FlowArtifactBinding]
        let profile: FlowArtifactBinding
        let deck: FlowArtifactBinding
        let technology: TechnologyIR
        let originalInputs: [URL]
    }
}
