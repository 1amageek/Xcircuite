public struct XcircuiteCanonicalMutationVerificationContract:
    Sendable,
    Hashable
{
    public let stageID: String
    public let evidenceType: String
    public let canonicalResultLogicalID: String
    public let attestationLogicalID: String

    public init(
        stageID: String,
        evidenceType: String,
        canonicalResultLogicalID: String,
        attestationLogicalID: String
    ) {
        self.stageID = stageID
        self.evidenceType = evidenceType
        self.canonicalResultLogicalID = canonicalResultLogicalID
        self.attestationLogicalID = attestationLogicalID
    }

    public static func contracts(
        forFacetID facetID: String
    ) throws(XcircuiteCanonicalMutationRegistrationError) -> [Self] {
        switch facetID {
        case "logic.rtl":
            return [
                Self(
                    stageID: "rtl.lint",
                    evidenceType: "rtl-lint-evidence",
                    canonicalResultLogicalID: "rtl-verification-result",
                    attestationLogicalID: "rtl.lint-candidate-attestation"
                ),
                Self(
                    stageID: "logic.synthesize",
                    evidenceType: "logic-synthesis-evidence",
                    canonicalResultLogicalID: "logic-synthesis-result",
                    attestationLogicalID: "logic.synthesize-candidate-attestation"
                ),
            ]
        case "logic.gate", "logic.actual-cell-artifacts":
            return [Self(
                stageID: "logic.equivalence",
                evidenceType: "logic-equivalence-evidence",
                canonicalResultLogicalID: "logic-equivalence-result",
                attestationLogicalID: "logic.equivalence-candidate-attestation"
            )]
        case "logic.power-intent":
            return [Self(
                stageID: "logic.power-intent",
                evidenceType: "power-intent-validation-evidence",
                canonicalResultLogicalID: "logic.power-intent-domain-result",
                attestationLogicalID: "logic.power-intent-candidate-attestation"
            )]
        case "pdk.profile":
            // Fresh domain admission is mandatory in its compiler; numerical evidence remains separate.
            return []
        case "pdk.process":
            return [Self(
                stageID: "pdk.validate",
                evidenceType: "pdk-validation-evidence",
                canonicalResultLogicalID: "pdk.validate-domain-result",
                attestationLogicalID: "pdk.validate-candidate-attestation"
            )]
        case "standard-cell.library":
            return [Self(
                stageID: "pdk.inspect-standard-view",
                evidenceType: "standard-view-inspection-evidence",
                canonicalResultLogicalID: "pdk.inspect-standard-view-domain-result",
                attestationLogicalID: "pdk.inspect-standard-view-candidate-attestation"
            )]
        case "circuit.structural":
            return [
                Self(
                    stageID: "simulation.core-spice",
                    evidenceType: "circuit-simulation-evidence",
                    canonicalResultLogicalID: "corespice-simulation-result",
                    attestationLogicalID: "simulation.core-spice-candidate-attestation"
                ),
                lvsContract,
            ]
        case "layout.physical":
            return [
                drcContract,
                lvsContract,
            ]
        case "physical.implementation":
            return [
                Self(stageID: "physical.review", evidenceType: "physical-review-evidence",
                     canonicalResultLogicalID: "physical-design-review-packet",
                     attestationLogicalID: "physical.review-candidate-attestation"),
                pexContract, timingContract, drcContract, lvsContract,
            ]
        case "parasitic.corner-bound":
            return [pexContract]
        case "timing.design":
            return [timingContract]
        case "dft.design":
            return [Self(
                stageID: "dft.oracle-correlation",
                evidenceType: "dft-oracle-correlation-evidence",
                canonicalResultLogicalID: "dft-oracle-correlation",
                attestationLogicalID: "dft.oracle-correlation-candidate-attestation"
            )]
        default:
            throw .unsupportedFacet(facetID)
        }
    }

    private static let pexContract = Self(
        stageID: "pex.extract", evidenceType: "pex-correlation-evidence",
        canonicalResultLogicalID: "pex-run-result",
        attestationLogicalID: "pex.extract-candidate-attestation"
    )

    private static let timingContract = Self(
        stageID: "timing.sta", evidenceType: "timing-sta-evidence",
        canonicalResultLogicalID: "timing-sta-result",
        attestationLogicalID: "timing.sta-candidate-attestation"
    )

    private static let drcContract = Self(
        stageID: "drc.native", evidenceType: "layout-drc-evidence",
        canonicalResultLogicalID: "drc-execution-result",
        attestationLogicalID: "drc.native-candidate-attestation"
    )

    private static let lvsContract = Self(
        stageID: "signoff.lvs",
        evidenceType: "lvs-equivalence-evidence",
        canonicalResultLogicalID: "lvs-execution-result",
        attestationLogicalID: "signoff.lvs-candidate-attestation"
    )
}
