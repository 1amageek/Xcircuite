import DesignFlowKernel
import Foundation
import Testing
@testable import Xcircuite

@Suite(.timeLimit(.minutes(1)))
struct ProfileRequestBoundaryTests {
    @Test func oversizedPathRefusesBeforeUnboundedHashOrRead() async throws {
        let fixture = try await ProfileFixture.make(); defer { fixture.remove() }
        let url = fixture.root.appending(path: "oversized.json")
        FileManager.default.createFile(atPath: url.path, contents: Data())
        let file = try FileHandle(forWritingTo: url)
        do { try file.truncate(atOffset: ProfileExecutionRequestLoading.maximumRequestBytes + 1); try file.close() }
        catch { try file.close(); throw error }
        let stage = try await ProfileSimulationFlowStageExecutor(stageID: "simulation.profile", requestInput: .path(url.path))
            .execute(stage: .init(stageID: "simulation.profile", displayName: "Bounded request"), context: fixture.context)
        #expect(stage.status == .blocked && stage.artifacts.isEmpty)
    }
    @Test func obsoleteRuntimeSchemaIsRejectedExplicitly() throws {
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(XcircuiteFlowRuntimeSpec.self, from: Data(#"{"schemaVersion":7,"executors":[]}"#.utf8))
        }
    }
}
