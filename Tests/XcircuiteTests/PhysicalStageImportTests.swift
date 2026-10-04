import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignFlowKernel
import Foundation
import PhysicalDesignCore
import Testing
@testable import Xcircuite

@Suite("Physical stage import admission", .timeLimit(.minutes(1)))
struct PhysicalStageImportTests {
    @Test("native physical registration requires actual verification stages and human decisions")
    func physicalRegistrationRequiresAllEvidence() throws {
        let spec = XcircuiteFlowStageExecutorSpec.physicalDesign(.init(
            stageID: "physical.floorplan", requestInput: .path("physical.json"), allowedStages: [.floorplan]))
        let registrations = try XcircuiteStageImportRegistrations.make(executors: [spec],
            inputReader: PhysicalImportFixedReader(bytes: []))
        let registration = try #require(registrations.first)
        #expect(registrations.count == 1)
        #expect(registration.registration.key.operationID == "physical.floorplan")
        #expect(registration.inputSchemaID == XcircuitePhysicalDesignImportPlanner.inputSchemaID)
        #expect(registration.targetFacetIDs.map(\.rawValue) == ["physical.implementation"])
        let stages = Set(registration.requiredVerification.compactMap(\.stageID))
        #expect(stages == ["physical.review", "pex.extract", "timing.sta", "drc.native", "signoff.lvs"])
        #expect(registration.requiredVerification.contains { $0.kind == .review })
        #expect(registration.requiredVerification.contains { $0.kind == .approval })
        let contracts = try XcircuiteCanonicalMutationVerificationContract.contracts(forFacetID: "physical.implementation")
        #expect(Set(contracts.map(\.stageID)) == stages)
        #expect(Set(contracts.map(\.attestationLogicalID)).count == 5)
    }

    @Test("export source reads reserve the explicit aggregate budget before I/O")
    func physicalSourceReadBudget() async throws {
        let first = try binding("a", bytes: Data([1, 2]))
        let second = try binding("b", bytes: Data([3, 4]))
        let reader = PhysicalImportCountingReader(bytes: [1, 2])
        let store = XcircuitePhysicalStageImportArtifactStore(reader: reader,
            declared: [first, second], maximumByteCount: 2)
        #expect(try await store.read(first) == Data([1, 2]))
        #expect(try await store.read(first) == Data([1, 2]))
        await #expect(throws: XcircuitePhysicalStageImportError.sourceBudgetExceeded) {
            _ = try await store.read(second)
        }
        #expect(await reader.count() == 1)
    }

    @Test("undeclared sources and writes cannot become successful exporter operations")
    func physicalSourceAuthorityAndReadOnlyBoundary() async throws {
        let source = try binding("a", bytes: Data([1]))
        let reader = PhysicalImportCountingReader(bytes: [1])
        let store = XcircuitePhysicalStageImportArtifactStore(reader: reader,
            declared: [], maximumByteCount: 10)
        await #expect(throws: XcircuitePhysicalStageImportError.undeclaredSourceArtifact(source.reference)) {
            _ = try await store.read(source)
        }
        await #expect(throws: XcircuitePhysicalStageImportError.readOnlyArtifactStore) {
            _ = try await store.write([])
        }
        #expect(await reader.count() == 0)
    }

    @Test("same DEF content has explicit producer and canonical input purposes")
    func purposeMappingRetainsOriginalIdentity() throws {
        let source = try binding("def", bytes: Data("VERSION 5.8 ;".utf8)).reference
        let producer = ArtifactReference(id: source.id,
            descriptor: ArtifactDescriptor(role: .output, kind: .layout, format: .def))
        let input = ArtifactReference(id: producer.id,
            descriptor: ArtifactDescriptor(role: .input, kind: .layout, format: .def))
        let mapping = XcircuitePhysicalPurposeBindingEvidence(producerDEF: producer,
            canonicalInputDEF: input, originalSnapshot: source,
            separatedObservationFields: ["implementationState.routingEvidence"])
        let decoded = try JSONDecoder().decode(XcircuitePhysicalPurposeBindingEvidence.self,
            from: JSONEncoder().encode(mapping))
        #expect(decoded == mapping)
        #expect(decoded.producerDEF.id == decoded.canonicalInputDEF.id)
        #expect(decoded.producerDEF.descriptor.role == .output)
        #expect(decoded.canonicalInputDEF.descriptor.role == .input)
    }

    private func binding(_ id: String, bytes: Data) throws -> PhysicalDesignArtifactBinding {
        try PhysicalDesignArtifactBinding(flowBinding: fixtureArtifactBinding(artifactID: id,
            path: "inputs/" + id, kind: .layout, format: .def,
            sha256: fixtureSHA256(data: bytes), byteCount: UInt64(bytes.count), role: .input))
    }
}

private struct PhysicalImportFixedReader: XcircuiteMutationInputReading {
    let bytes: [UInt8]
    func readMutationInput(_ binding: FlowArtifactBinding, maximumByteCount: UInt64) async throws -> [UInt8] { bytes }
}

private actor PhysicalImportCountingReader: XcircuiteMutationInputReading {
    let bytes: [UInt8]
    private var reads = 0
    init(bytes: [UInt8]) { self.bytes = bytes }
    func readMutationInput(_ binding: FlowArtifactBinding, maximumByteCount: UInt64) async throws -> [UInt8] {
        reads += 1; return bytes
    }
    func count() -> Int { reads }
}
