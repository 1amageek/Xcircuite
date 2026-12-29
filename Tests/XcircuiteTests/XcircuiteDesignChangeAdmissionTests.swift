import DesignFlowKernel
import Foundation
import Testing
import Xcircuite

@Suite("Design change admission")
struct XcircuiteDesignChangeAdmissionTests {
    @Test("a defective document names its location and stores nothing")
    func rejectsDefectiveDocuments() async throws {
        let fixture = try await DesignChangeAdmissionFixture.make()
        defer { remove(fixture.root) }
        let valid = try fixture.document()
        let text = try #require(String(data: valid, encoding: .utf8))
        func edited(_ path: [String], _ key: String, _ value: Any) throws -> Data {
            try fixture.document { object in
                object = Self.setting(value, key: key, at: path[...], in: object)
            }
        }
        let missing: (String) -> XcircuiteAuthoredJSONError = {
            .invalidValue(location: "$", reason: "The required key \"\($0)\" is missing.")
        }
        let null = "Null is not accepted. Omit the key instead."
        let cases: [(Data, XcircuiteAuthoredJSONError)] = [
            (try fixture.document { $0["author"] = nil }, missing("author")),
            (try fixture.document { $0["basis"] = nil }, missing("basis")),
            (try edited([], "rationale", "x"), .unknownKey("rationale", location: "$")),
            (try edited(["editScope", "budget"], "retry", 2), .unknownKey("retry", location: "$.editScope.budget")),
            (try edited(["mutationInputArtifact"], "note", "x"), .unknownKey("note", location: "$.mutationInputArtifact")),
            (try edited([], "hint", NSNull()), .invalidValue(location: "$.hint", reason: null)),
            (Data(text.replacingOccurrences(
                of: "\"changeID\" :",
                with: "\"changeID\" : \"other\", \"changeID\" :"
            ).utf8), .duplicateKey("changeID", location: "$")),
            (Data(text.replacingOccurrences(
                of: "\"maximumPayloadByteCount\" :",
                with: "\"maximumPayloadByteCount\" : 1, \"maximumPayloadByteCount\" :"
            ).utf8), .duplicateKey("maximumPayloadByteCount", location: "$.editScope.budget")),
            (try fixture.document { object in
                var requirements = try #require(object["verificationRequirements"] as? [[String: Any]])
                requirements[requirements.count - 1]["weight"] = 1
                object["verificationRequirements"] = requirements
            }, .unknownKey(
                "weight",
                location: "$.verificationRequirements[\(fixture.registration.requiredVerification.count - 1)]"
            )),
        ]
        for (content, expected) in cases {
            #expect(content != valid)
            await #expect(throws: XcircuiteDesignChangeArtifactStoreError.invalidDocument(expected)) {
                try await fixture.artifactStore.admit(content, runID: fixture.runID)
            }
        }
        #expect(!fixture.hasStoredChange)
    }

    @Test("a change that disagrees with the registry names both values")
    func rejectsRegistryMismatch() async throws {
        let fixture = try await DesignChangeAdmissionFixture.make()
        defer { remove(fixture.root) }
        let registration = fixture.registration
        let unknown = XcircuiteOperationKey(domainID: fixture.operationKey.domainID, operationID: "absent")
        let requirementIDs = registration.requiredVerification.map(\.requirementID).sorted()
        #expect(!requirementIDs.isEmpty)
        let cases: [(Data, XcircuiteDesignChangeValidationError)] = [
            (try fixture.document { object in
                object["operationKey"] = Self.setting(
                    "absent", key: "operationID", at: [],
                    in: try #require(object["operationKey"] as? [String: Any])
                )
            }, .operationNotRegistered(unknown)),
            (try fixture.document { $0["handlerVersion"] = "0" }, .handlerVersionMismatch(
                expected: registration.registration.handlerVersion, actual: "0"
            )),
            (try fixture.document { $0["inputSchemaID"] = "other" }, .inputSchemaMismatch(
                expected: registration.inputSchemaID, actual: "other"
            )),
            (try fixture.document { $0["verificationRequirements"] = [] }, .verificationRequirementsMismatch(
                missing: requirementIDs, unexpected: []
            )),
        ]
        for (content, expected) in cases {
            await #expect(throws: XcircuiteDesignChangeArtifactStoreError.invalidChange(expected)) {
                try await fixture.artifactStore.admit(content, runID: fixture.runID)
            }
        }
        await #expect(throws: XcircuiteDesignChangeArtifactStoreError.runMismatch(
            expected: "other-run", actual: fixture.runID
        )) {
            try await fixture.artifactStore.admit(fixture.document(), runID: "other-run")
        }
        #expect(!fixture.hasStoredChange)
    }

    @Test("a change is refused when its input is over budget, foreign, altered or absent")
    func rejectsUnusableInput() async throws {
        let fixture = try await DesignChangeAdmissionFixture.make()
        defer { remove(fixture.root) }
        let byteCount = fixture.input.reference.byteCount

        await #expect {
            try await fixture.artifactStore.admit(
                fixture.document(maximumPayloadByteCount: byteCount - 1),
                runID: fixture.runID
            )
        } throws: { error in
            switch error as? XcircuiteDesignChangeArtifactStoreError {
            case .mutationInputOverBudget(byteCount - 1, byteCount),
                 .invalidChange(.mutationInputExceedsBudget(byteCount, byteCount - 1)): true
            default: false
            }
        }

        _ = try await prepareTestRun(runID: "second-run", store: fixture.store)
        await #expect(throws: XcircuiteDesignChangeArtifactStoreError.mutationInputNotRetained(
            logicalID: fixture.input.logicalID, runID: "second-run"
        )) {
            try await fixture.artifactStore.admit(
                fixture.document { $0["runID"] = "second-run" },
                runID: "second-run"
            )
        }

        guard case .local(_, _, let path) = fixture.input.availability else {
            Issue.record("The input is not local.")
            return
        }
        let url = fixture.root.appending(path: path.stringValue)
        let content = try fixture.document()
        var bytes = try Data(contentsOf: url)
        bytes[bytes.startIndex] ^= 1
        try FileManager.default.removeItem(at: url)
        for isAltered in [false, true] {
            if isAltered { try bytes.write(to: url) }
            await #expect {
                try await fixture.artifactStore.admit(content, runID: fixture.runID)
            } throws: { error in
                guard case .artifactUnavailable(let logicalID, let issues)
                    = error as? XcircuiteDesignChangeArtifactStoreError else { return false }
                return logicalID == fixture.input.logicalID && !issues.isEmpty
            }
        }
        #expect(!fixture.hasStoredChange)
    }

    private static func setting(
        _ value: Any,
        key: String,
        at path: ArraySlice<String>,
        in object: [String: Any]
    ) -> [String: Any] {
        var object = object
        if let first = path.first {
            object[first] = setting(
                value, key: key, at: path.dropFirst(),
                in: object[first] as? [String: Any] ?? [:]
            )
        } else {
            object[key] = value
        }
        return object
    }

    private func remove(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            Issue.record("Failed to remove the fixture: \(error)")
        }
    }
}
