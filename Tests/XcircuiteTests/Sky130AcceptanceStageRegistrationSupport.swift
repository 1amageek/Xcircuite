import PEXEngine
@testable import Xcircuite

enum Sky130AcceptanceStageRegistrationSupport {
    static func addingMissingRegistrations(
        to existing: [XcircuiteFlowStageRegistration],
        for requirements: [XcircuiteVerificationRequirement]
    ) throws -> [XcircuiteFlowStageRegistration] {
        var registrations = existing
        var registeredStageIDs = Set(existing.map { $0.spec.stageID })
        let requiredStageIDs = Set(requirements.compactMap(\.stageID))
        for stageID in requiredStageIDs.sorted()
            where registeredStageIDs.insert(stageID).inserted {
            registrations.append(try syntheticRegistration(for: stageID))
        }
        return registrations
    }

    private static func syntheticRegistration(
        for stageID: String
    ) throws -> XcircuiteFlowStageRegistration {
        XcircuiteFlowStageRegistration(
            domainID: "acceptance-synthetic-verification",
            handlerVersion: "sky130-open-reference-corpus-v1",
            handlerIdentity: "XcircuiteTests.Sky130AcceptanceFlowStageExecutor",
            spec: try stageSpec(for: stageID)
        )
    }

    private static func stageSpec(
        for stageID: String
    ) throws -> XcircuiteFlowStageExecutorSpec {
        switch stageID {
        case "rtl.lint":
            return .rtlVerification(.init(
                stageID: stageID,
                analysis: .lint,
                rtlInput: .path("inputs/top.sv"),
                pdkInput: .path("inputs/pdk.json"),
                topModuleName: "top"
            ))
        case "logic.synthesize":
            return .logicSynthesis(.init(
                stageID: stageID,
                requestPath: "inputs/logic-synthesis-request.json"
            ))
        case "logic.equivalence":
            return .logicEquivalence(.init(
                stageID: stageID,
                requestPath: "inputs/logic-equivalence-request.json"
            ))
        case "layout.command":
            return .layoutCommand(.init(
                stageID: stageID,
                requestPath: "inputs/layout-command-request.json"
            ))
        case "drc.native":
            return .nativeDRC(.init(
                stageID: stageID,
                layoutPath: "inputs/layout.json",
                topCell: "top",
                technologyPath: "inputs/pdk.json"
            ))
        case "signoff.lvs":
            return .nativeLVS(.init(
                stageID: stageID,
                layoutNetlistPath: "inputs/layout.spice",
                schematicNetlistPath: "inputs/schematic.spice",
                topCell: "top"
            ))
        case "pex.extract":
            return .pex(.init(
                stageID: stageID,
                layoutPath: "inputs/layout.gds",
                layoutFormat: .gds,
                sourceNetlistPath: "inputs/schematic.spice",
                topCell: "top",
                corners: [PEXCorner(id: "tt")],
                technology: .jsonFile(path: "inputs/pex-technology.json"),
                backendSelection: PEXBackendSelection(backendID: "native")
            ))
        case "simulation.core-spice":
            return .coreSpiceSimulation(.init(
                stageID: stageID,
                netlistInput: .path("inputs/simulation.spice")
            ))
        case "dft.oracle-correlation":
            return .dftOracleCorrelation(.init(
                stageID: stageID,
                corpusInput: .path("inputs/dft-corpus.json"),
                observationsInput: .path("inputs/dft-observations.json")
            ))
        case "physical.review":
            return .physicalReview(.init(
                stageID: stageID,
                manifestInput: .path("inputs/physical-review-manifest.json")
            ))
        case "timing.sta":
            return .timingSTA(.init(
                stageID: stageID,
                inputs: TimingSTAFlowInputs(
                    design: .path("inputs/timing-design.json"),
                    libraries: [.init(input: .path("inputs/standard-cells.lib"), cornerIDs: ["typical"])],
                    constraints: .path("inputs/timing-constraints.json"),
                    pdkManifest: .path("inputs/pdk.json"),
                    topDesignName: "top",
                    processID: "sky130a",
                    pdkVersion: "open-reference-v1",
                    pdkDigest: String(repeating: "0", count: 64),
                    cornerIDs: ["typical"]
                )
            ))
        case "electrical-signoff":
            return .electricalSignoff(.init(
                stageID: stageID,
                requestPath: "inputs/electrical-signoff-request.json"
            ))
        default:
            throw Sky130AcceptanceStageRegistrationError
                .unsupportedStage(stageID)
        }
    }
}

enum Sky130AcceptanceStageRegistrationError: Error, Sendable, Hashable {
    case unsupportedStage(String)
}
