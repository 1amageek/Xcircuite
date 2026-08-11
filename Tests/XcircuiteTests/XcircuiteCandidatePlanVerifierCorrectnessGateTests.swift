import Foundation
import Testing
@testable import Xcircuite
import CircuiteFoundation
import DesignFlowKernel

@Suite("Xcircuite candidate plan verifier correctness gates")
struct XcircuiteCandidatePlanVerifierCorrectnessGateTests {
    private func makeVerifier() throws -> XcircuiteCandidatePlanVerifier {
        let store = try XcircuiteWorkspaceStore(projectRoot: FileManager.default.temporaryDirectory)
        return XcircuiteCandidatePlanVerifier(
            workspaceStore: store,
            artifactStore: XcircuitePlanningArtifactStore(workspaceStore: store)
        )
    }

    @Test func artifactReferencesPreserveIdentityAndIntegrityMetadata() async throws {
        let canonicalBinding = try fixtureArtifactBinding(
            artifactID: "planning-native-drc-result",
            path: ".xcircuite/runs/run-evidence/planning/native-drc/result.json",
            kind: .report,
            format: .json,
            sha256: String(repeating: "a", count: 64),
            byteCount: 7,
        )

        let artifact = canonicalBinding.reference

        #expect(canonicalBinding.logicalID == "planning-native-drc-result")
        #expect(canonicalBinding.availability.artifactID == artifact.id)
        #expect(artifact.descriptor.role == .input)
        #expect(artifact.digest.hexadecimalValue == String(repeating: "a", count: 64))
        #expect(artifact.byteCount == 7)
        #expect(uniqueArtifactReferences([artifact, artifact]) == [artifact])
    }

    @Test func symbolicPreflightRequiresDatabaseBoundVerification() async throws {
        let gate = try makeVerifier().databaseBoundVerificationCorrectnessGate()

        #expect(gate.gateID == "database-bound-verification")
        #expect(gate.status == "pending")
        #expect(gate.diagnostics.contains {
            $0.code == "database-bound-verification-required"
        })
        #expect(gate.nextActions.contains("dispatch-candidate-verification"))
    }

    @Test func verificationStatusRejectsFailedCorrectnessGateEvenWhenAcceptedFlagIsStale() async throws {
        let verification = XcircuitePlanVerification(
            problemID: "problem",
            planID: "plan",
            runID: "run-evidence",
            verificationMode: "post-execution",
            candidatePlanRef: try fixtureArtifactReference(
                artifactID: XcircuitePlanningArtifactStore.candidatePlanArtifactID,
                path: ".xcircuite/runs/run-evidence/planning/candidate-plan.json",
                kind: .other,
                format: .json
            ),
            stepResults: [
                XcircuitePlanVerificationStepResult(
                    stepID: "step-1",
                    order: 1,
                    actionID: "action-1",
                    domainID: "layout-edit",
                    operationID: "layout.create-cell",
                    status: "executed",
                    gateIDs: ["native-drc"]
                ),
            ],
            gateResults: [
                XcircuitePlanVerificationGateResult(
                    gateID: "native-drc",
                    required: true,
                    status: "passed"
                ),
            ],
            correctnessGateResults: [
                XcircuitePlanningCorrectnessGateResult(
                    gateID: "database-bound-verification",
                    status: "failed",
                    summary: "Missing database-bound verification evidence."
                ),
            ],
            artifactBindings: [],
            diagnostics: [],
            accepted: true,
            nextActions: []
        )

        #expect(try makeVerifier().verificationStatus(for: verification) == "rejected")
    }
}
