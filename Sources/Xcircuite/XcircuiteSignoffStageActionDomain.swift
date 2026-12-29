/// Declares the evidence that Xcircuite flow stages add around DRC, LVS, and PEX results.
///
/// The engines declare what they produce themselves. These operations state only
/// what the Xcircuite stages persist and check.
struct XcircuiteSignoffStageActionDomain: Sendable {
    static let domainID = "signoff-stages"

    /// The action domain owned by Xcircuite.
    var domain: XcircuiteActionDomain {
        XcircuiteActionDomain(
            domainID: Self.domainID,
            ownerPackages: ["Xcircuite"],
            operations: [
                // Entry point: `DRCFlowStageExecutor`.
                operation("signoff-stages.drc", summary: "drc-summary", gate: "drc-artifacts"),
                // Entry point: `LVSFlowStageExecutor`.
                operation("signoff-stages.lvs", summary: "lvs-summary", gate: "lvs-artifacts"),
                // Entry point: `PEXFlowStageExecutor`.
                operation("signoff-stages.pex", summary: "pex-summary", gate: "pex-flow-artifacts"),
            ]
        )
    }

    private func operation(
        _ id: String,
        summary: String,
        gate: String
    ) -> XcircuiteActionDomainOperation {
        XcircuiteActionDomainOperation(
            operationID: id,
            maturity: .implemented,
            inputRefs: ["artifact-reference", "execution-provenance"],
            preconditions: ["engine-result-produced"],
            effects: ["review-summary-persisted", "engine-artifacts-indexed"],
            producedArtifacts: [summary],
            verificationGates: ["artifact-integrity", gate],
            reversible: false
        )
    }
}
