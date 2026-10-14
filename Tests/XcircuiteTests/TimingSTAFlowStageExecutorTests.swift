import STAEngine
import Foundation
import Testing
import Xcircuite

@Suite("Timing STA flow executor")
struct TimingSTAFlowStageExecutorTests {
    @Test("executor configuration is Codable and targets the timing stage")
    func configurationRoundTrip() async throws {
        let inputs = TimingSTAFlowInputs(
            design: .path("design.json"),
            libraries: [.init(input: .path("library.lib"), cornerIDs: ["typical"])],
            constraints: .path("constraints.sdc"),
            pdkManifest: .path("pdk.json"),
            topDesignName: "top",
            processID: "test-process",
            pdkVersion: "1",
            pdkDigest: "digest",
            modeIDs: ["functional"],
            cornerIDs: ["typical"],
            analysisKinds: [.setup, .hold]
        )
        let encoded = try Foundation.JSONEncoder().encode(inputs)
        let decoded = try Foundation.JSONDecoder().decode(TimingSTAFlowInputs.self, from: encoded)
        let executor = TimingSTAFlowStageExecutor(inputs: decoded)
        #expect(executor.stageID == "timing.sta")
        #expect(executor.toolID == "native-sta")
        #expect(decoded.modeIDs == ["functional"])
        #expect(decoded.cornerIDs == ["typical"])
        #expect(decoded.libraries == [.init(input: .path("library.lib"), cornerIDs: ["typical"])])
        try decoded.validateCornerMapping()
    }

    @Test("missing and ambiguous corner mappings are rejected by their input owner", arguments: [
        "missing-selected", "duplicate-selected", "empty-library", "duplicate-library", "ambiguous", "unmapped"
    ])
    func rejectsInvalidMapping(_ failure: String) throws {
        var inputs = Self.inputs()
        let error: TimingSTAInputError
        switch failure {
        case "missing-selected": inputs.cornerIDs = []; error = .emptyRequestedCorners
        case "duplicate-selected": inputs.cornerIDs = ["typical", "typical"]; error = .duplicateRequestedCorner("typical")
        case "empty-library": inputs.libraries[0].cornerIDs = []; error = .emptyLibraryCorners(0)
        case "duplicate-library": inputs.libraries[0].cornerIDs = ["typical", "typical"]; error = .duplicateLibraryCorner(libraryIndex: 0, cornerID: "typical")
        case "ambiguous": inputs.libraries.append(inputs.libraries[0]); error = .ambiguousCorner("typical")
        default: inputs.cornerIDs = ["slow"]; error = .unmappedCorner("slow")
        }
        #expect(throws: error) { try inputs.validateCornerMapping() }
        #expect(throws: XcircuiteFlowRuntimeSpecError.self) {
            try XcircuiteFlowRuntimeSpec(executors: [.timingSTA(.init(inputs: inputs))]).validate()
        }
    }

    @Test("raw legacy library references and omitted selected corners do not acquire inferred mappings")
    func rejectsImplicitMappingSchema() throws {
        let encoded = try JSONEncoder().encode(Self.inputs())
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object["libraries"] = [["kind": "path", "value": "library.lib"]]
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(TimingSTAFlowInputs.self, from: JSONSerialization.data(withJSONObject: object))
        }
        object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "cornerIDs")
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(TimingSTAFlowInputs.self, from: JSONSerialization.data(withJSONObject: object))
        }
    }

    @Test("STA byte ceiling preserves absent defaults and rejects invalid present values", arguments: [
        "absent", "valid", "zero", "null", "malformed"
    ])
    func byteCeilingSchema(_ value: String) throws {
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.inputs())) as? [String: Any])
        switch value {
        case "valid": object["maximumInputBytes"] = 16 * 1024 * 1024
        case "zero": object["maximumInputBytes"] = 0
        case "null": object["maximumInputBytes"] = NSNull()
        case "malformed": object["maximumInputBytes"] = "16MiB"
        default: object.removeValue(forKey: "maximumInputBytes")
        }
        let data = try JSONSerialization.data(withJSONObject: object)
        if value == "absent" || value == "valid" {
            let inputs = try JSONDecoder().decode(TimingSTAFlowInputs.self, from: data)
            #expect(inputs.maximumInputBytes == (value == "valid" ? UInt64(16 * 1024 * 1024) : nil))
            let reloaded = try JSONDecoder().decode(TimingSTAFlowInputs.self, from: JSONEncoder().encode(inputs))
            #expect(reloaded == inputs)
            try inputs.validateCornerMapping()
        } else {
            #expect(throws: DecodingError.self) {
                _ = try JSONDecoder().decode(TimingSTAFlowInputs.self, from: data)
            }
        }
        var invalid = Self.inputs()
        invalid.maximumInputBytes = 0
        #expect(throws: TimingSTAInputError.invalidMaximumInputBytes) { try invalid.validateCornerMapping() }
    }

    private static func inputs() -> TimingSTAFlowInputs {
        TimingSTAFlowInputs(
            design: .path("design.json"),
            libraries: [.init(input: .path("library.lib"), cornerIDs: ["typical"])],
            constraints: .path("constraints.sdc"), pdkManifest: .path("pdk.json"),
            topDesignName: "top", processID: "fixture-process", pdkVersion: "1",
            pdkDigest: String(repeating: "0", count: 64), cornerIDs: ["typical"]
        )
    }
}
