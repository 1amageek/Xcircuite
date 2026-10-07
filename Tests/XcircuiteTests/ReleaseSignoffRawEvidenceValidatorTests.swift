import CircuiteFoundation
import DesignFlowKernel
import DRCEngine
import Foundation
import LVSEngine
import Testing
import TimingCore
import ToolQualification
@testable import Xcircuite

@Suite("Release signoff raw evidence validation")
struct ReleaseSignoffRawEvidenceValidatorTests {
    @Test("timing accepts exact content identity at another retained location")
    func timingAcceptsRelocatedCanonicalArtifact() async throws {
        let fixture = try fixture()
        defer { remove(fixture.root) }
        let runID = "raw-evidence-timing"
        let bytes = Data("{\"slack\":0.1}".utf8)
        let canonical = try await persist(
            bytes,
            logicalID: "timing-report",
            path: "evidence/\(runID)/timing/report.json",
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            ),
            fixture: fixture
        )
        let sameContentAtAnotherLocation = try await persist(
            bytes,
            logicalID: "timing-report-copy",
            path: "evidence/\(runID)/timing-copy/report.json",
            descriptor: canonical.descriptor,
            fixture: fixture
        )
        let executionProvenance = try provenance(fixture: fixture)

        #expect(canonical.reference == sameContentAtAnotherLocation.reference)
        #expect(canonical.availability != sameContentAtAnotherLocation.availability)

        try await ReleaseSignoffRawEvidenceValidator().validateTiming(
            provenance: executionProvenance,
            resultArtifacts: [canonical.reference],
            qualificationScope: fixture.scope,
            rawEvidence: [sameContentAtAnotherLocation],
            reading: fixture.store
        )
    }

    @Test("timing rejects wrong digest, count, descriptor, and producer bindings")
    func timingRejectsInvalidExactBindings() async throws {
        let fixture = try fixture()
        defer { remove(fixture.root) }
        let canonical = try await persist(
            Data("{\"slack\":0.1}".utf8),
            logicalID: "timing-report",
            path: "evidence/raw-evidence-invalid/timing/report.json",
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            ),
            fixture: fixture
        )
        let wrongDigestReference = try ArtifactReference(
            digest: ContentDigest(
                algorithm: .sha256,
                hexadecimalValue: String(repeating: "f", count: 64)
            ),
            byteCount: canonical.reference.byteCount,
            descriptor: canonical.descriptor
        )
        let wrongCountReference = try ArtifactReference(
            digest: canonical.reference.digest,
            byteCount: canonical.reference.byteCount + 1,
            descriptor: canonical.descriptor
        )
        let wrongDescriptorReference = ArtifactReference(
            id: canonical.reference.id,
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .text
            )
        )
        let wrongProducer = try ProducerIdentity(
            kind: .engine,
            identifier: "other-engine",
            version: fixture.producer.version,
            build: fixture.producer.build
        )
        let invalidBindings = [
            try replacingReference(canonical, with: wrongDigestReference),
            try replacingReference(canonical, with: wrongCountReference),
            try replacingReference(canonical, with: wrongDescriptorReference),
            try replacingProducer(canonical, with: wrongProducer),
        ]
        let executionProvenance = try provenance(fixture: fixture)

        for invalidBinding in invalidBindings {
            await #expect(throws: ReleaseSignoffEvidenceAssemblyError.self) {
                try await ReleaseSignoffRawEvidenceValidator().validateTiming(
                    provenance: executionProvenance,
                    resultArtifacts: [canonical.reference],
                    qualificationScope: fixture.scope,
                    rawEvidence: [invalidBinding],
                    reading: fixture.store
                )
            }
        }
    }

    @Test("timing rejects tampered retained content")
    func timingRejectsTamperedRetainedContent() async throws {
        let fixture = try fixture()
        defer { remove(fixture.root) }
        let path = "evidence/raw-evidence-tamper/timing/report.json"
        let canonical = try await persist(
            Data("{\"slack\":0.1}".utf8),
            logicalID: "timing-report",
            path: path,
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            ),
            fixture: fixture
        )
        try Data("{\"slack\":-1.0}".utf8).write(
            to: fixture.root.appending(path: path),
            options: .atomic
        )

        await #expect(throws: XcircuiteWorkspaceStoreError.self) {
            try await ReleaseSignoffRawEvidenceValidator().validateTiming(
                provenance: try provenance(fixture: fixture),
                resultArtifacts: [canonical.reference],
                qualificationScope: fixture.scope,
                rawEvidence: [canonical],
                reading: fixture.store
            )
        }
    }

    @Test("timing rejects missing retained raw evidence")
    func timingRejectsMissingRawEvidence() async throws {
        let fixture = try fixture()
        defer { remove(fixture.root) }
        let canonical = try await persist(
            Data("{\"slack\":0.1}".utf8),
            logicalID: "timing-report",
            path: "evidence/raw-evidence-missing/timing/report.json",
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .report,
                format: .json
            ),
            fixture: fixture
        )

        await #expect(throws: ReleaseSignoffEvidenceAssemblyError.self) {
            try await ReleaseSignoffRawEvidenceValidator().validateTiming(
                provenance: try provenance(fixture: fixture),
                resultArtifacts: [canonical.reference],
                qualificationScope: fixture.scope,
                rawEvidence: [],
                reading: fixture.store
            )
        }
    }

    private func persist(
        _ content: Data,
        logicalID: String,
        path: String,
        descriptor: ArtifactDescriptor,
        fixture: Fixture
    ) async throws -> FlowArtifactBinding {
        try await fixture.store.persistProjectArtifact(
            content: content,
            logicalID: logicalID,
            relativePath: try relativePath(path),
            descriptor: descriptor,
            producer: fixture.producer,
            mode: .immutable
        )
    }

    @Test("DRC cannot pass release without retained raw artifacts")
    func drcRequiresRetainedRawArtifacts() async throws {
        let fixture = try fixture()
        defer { remove(fixture.root) }
        let request = DRCRequest(
            layoutURL: URL(filePath: "/fixture/layout.json"),
            topCell: "TOP",
            backendSelection: DRCBackendSelection(backendID: "native"),
            executionInputArtifacts: [fixture.input.reference]
        )
        let execution = DRCExecutionResult(
            request: request,
            result: DRCResult(
                backendID: "native",
                toolName: "Native DRC",
                success: true,
                completed: true,
                logPath: ""
            ),
            artifactRunID: "raw-evidence-drc",
            provenance: try provenance(fixture: fixture)
        )

        await #expect(throws: ReleaseSignoffEvidenceAssemblyError.self) {
            try await ReleaseSignoffRawEvidenceValidator().validateDRC(
                execution,
                qualificationScope: fixture.scope,
                manifestArtifact: nil,
                reportArtifact: nil,
                rawEvidence: [],
                reading: fixture.store
            )
        }
    }

    @Test("LVS cannot pass release without retained raw artifacts")
    func lvsRequiresRetainedRawArtifacts() async throws {
        let fixture = try fixture()
        defer { remove(fixture.root) }
        let request = LVSRequest(
            layoutNetlistURL: URL(filePath: "/fixture/layout.spice"),
            schematicNetlistURL: URL(filePath: "/fixture/schematic.spice"),
            topCell: "TOP",
            backendSelection: LVSBackendSelection(backendID: "native"),
            executionInputBindings: [
                try fixture.input.lvsArtifactBinding(for: .layoutNetlist, relativeTo: fixture.root)
            ]
        )
        let execution = LVSExecutionResult(
            request: request,
            result: LVSResult(
                backendID: "native",
                toolName: "Native LVS",
                executionStatus: .completed,
                verdict: .match,
                readiness: .ready,
                logPath: ""
            ),
            provenance: try provenance(fixture: fixture)
        )

        await #expect(throws: ReleaseSignoffEvidenceAssemblyError.self) {
            try await ReleaseSignoffRawEvidenceValidator().validateLVS(
                execution,
                qualificationScope: fixture.scope,
                manifestArtifact: nil,
                reportArtifact: nil,
                rawEvidence: [],
                reading: fixture.store
            )
        }
    }

    @Test("DRC input coverage compares the complete artifact identity")
    func drcInputCoverageRejectsContentEquivalentSubstitution() throws {
        let digest = try ContentDigest(
            algorithm: .sha256,
            hexadecimalValue: String(repeating: "b", count: 64)
        )
        let source = try ArtifactReference(
            digest: digest,
            byteCount: 1,
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .layout,
                format: .gdsii
            )
        )
        let substituted = ArtifactReference(
            id: source.id,
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .layout,
                format: .oasis
            )
        )
        let record = DRCArtifactRecord(
            id: "input-layout",
            kind: .layout,
            path: "retained-artifacts/input-layout/layout.gds",
            byteCount: 1,
            sha256: digest.hexadecimalValue,
            sourceReference: substituted
        )

        #expect(throws: ReleaseSignoffEvidenceAssemblyError.self) {
            try ReleaseSignoffRawEvidenceValidator().validateDRCInputCoverage(
                [record],
                provenanceInputs: [source]
            )
        }
    }

    @Test("LVS derived netlist retains its producer-bound output identity")
    func lvsInputCoverageValidatesDerivedIdentity() throws {
        let fixture = try fixture()
        defer { remove(fixture.root) }
        let sourceDigest = try ContentDigest(
            algorithm: .sha256,
            hexadecimalValue: String(repeating: "b", count: 64)
        )
        let derivedDigest = try ContentDigest(
            algorithm: .sha256,
            hexadecimalValue: String(repeating: "c", count: 64)
        )
        let source = try ArtifactReference(
            digest: sourceDigest,
            byteCount: 1,
            descriptor: ArtifactDescriptor(
                role: .input,
                kind: .netlist,
                format: .spice
            )
        )
        let derived = try ArtifactReference(
            digest: derivedDigest,
            byteCount: 2,
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .netlist,
                format: .spice
            )
        )
        let sourceRecord = LVSArtifactRecord(
            id: "input-schematic-netlist",
            kind: .schematicNetlist,
            path: "retained-artifacts/input-schematic-netlist/schematic.spice",
            byteCount: 1,
            sha256: sourceDigest.hexadecimalValue,
            sourceReference: source
        )
        let derivedRecord = LVSArtifactRecord(
            id: "input-layout-netlist",
            kind: .layoutNetlist,
            path: "retained-artifacts/input-layout-netlist/extracted-layout.spice",
            byteCount: 2,
            sha256: derivedDigest.hexadecimalValue,
            derivedReference: derived,
            derivedProducer: fixture.producer
        )
        let validator = ReleaseSignoffRawEvidenceValidator()

        try validator.validateLVSInputCoverage(
            [sourceRecord, derivedRecord],
            provenanceInputs: [source, derived],
            allowsDerivedLayoutNetlist: true
        )

        let substituted = ArtifactReference(
            id: derived.id,
            descriptor: ArtifactDescriptor(
                role: .output,
                kind: .netlist,
                format: .json
            )
        )
        let substitutedRecord = LVSArtifactRecord(
            id: derivedRecord.id,
            kind: derivedRecord.kind,
            path: derivedRecord.path,
            byteCount: derivedRecord.byteCount,
            sha256: derivedRecord.sha256,
            derivedReference: substituted,
            derivedProducer: derivedRecord.derivedProducer
        )
        #expect(throws: ReleaseSignoffEvidenceAssemblyError.self) {
            try validator.validateLVSInputCoverage(
                [sourceRecord, substitutedRecord],
                provenanceInputs: [source, derived],
                allowsDerivedLayoutNetlist: true
            )
        }
    }

    private func fixture() throws -> Fixture {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "xcircuite-raw-evidence-validator-\(UUID().uuidString)"
        )
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let producer = try ProducerIdentity(
            kind: .engine,
            identifier: "fixture-engine",
            version: "1.0.0",
            build: String(repeating: "a", count: 64)
        )
        let inputURL = root.appending(path: "fixture-input.json")
        try Data("fixture-input".utf8).write(to: inputURL, options: .atomic)
        let input = try StageArtifactReferenceBuilder().reference(
            for: inputURL,
            projectRoot: root,
            artifactID: "fixture-input",
            role: .input,
            kind: .input,
            format: .json
        )
        return Fixture(
            root: root,
            store: try XcircuiteWorkspaceStore(projectRoot: root),
            producer: producer,
            input: input,
            scope: ToolQualificationScope(
                implementationID: producer.identifier,
                toolVersion: producer.version,
                binaryDigest: producer.build ?? "",
                algorithmVersion: "fixture-v1",
                processProfileID: "fixture-process",
                processProfileDigest: String(repeating: "c", count: 64),
                deckDigest: String(repeating: "d", count: 64)
            )
        )
    }

    private func provenance(fixture: Fixture) throws -> ExecutionProvenance {
        try ExecutionProvenance(
            producer: fixture.producer,
            inputs: [fixture.input.reference],
            invocation: ExecutionInvocation.inProcess(entryPoint: "Fixture.execute"),
            environment: ExecutionEnvironmentFingerprint(
                platform: "test",
                architecture: "test",
                toolchain: "fixture",
                environmentDigest: try ContentDigest(
                    algorithm: .sha256,
                    hexadecimalValue: String(repeating: "e", count: 64)
                )
            ),
            startedAt: Date(timeIntervalSince1970: 1),
            completedAt: Date(timeIntervalSince1970: 2)
        )
    }

    private func replacingReference(
        _ binding: FlowArtifactBinding,
        with reference: ArtifactReference
    ) throws -> FlowArtifactBinding {
        try FlowArtifactBinding(
            logicalID: binding.logicalID,
            reference: reference,
            availability: .local(
                artifactID: reference.id,
                rootID: try binding.requireLocalRootID(),
                relativePath: try binding.requireLocalRelativePath()
            ),
            producer: binding.producer
        )
    }

    private func replacingProducer(
        _ binding: FlowArtifactBinding,
        with producer: ProducerIdentity
    ) throws -> FlowArtifactBinding {
        try FlowArtifactBinding(
            logicalID: binding.logicalID,
            reference: binding.reference,
            availability: binding.availability,
            producer: producer
        )
    }

    private func relativePath(_ path: String) throws -> ArtifactRelativePath {
        try ArtifactRelativePath(segments: path.split(separator: "/").map(String.init))
    }

    private func remove(_ root: URL) {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove raw evidence fixture: \(error)")
        }
    }

    private struct Fixture {
        let root: URL
        let store: XcircuiteWorkspaceStore
        let producer: ProducerIdentity
        let input: FlowArtifactBinding
        let scope: ToolQualificationScope
    }
}
