public extension XcircuiteFlowStageExecutorSpec {
    var operationDomainID: String {
        switch self {
        case .logicElaboration, .powerIntent:
            "logic-design"
        case .logicLowering, .logicSimulation, .logicSynthesis,
             .logicEquivalence, .logicEvidenceValidation:
            "logic-execution"
        case .layoutCommand:
            "layout-edit"
        case .nativeDRC:
            "drc-signoff"
        case .nativeLVS:
            "lvs-signoff"
        case .pex:
            "pex-extraction"
        case .profileSimulation, .coreSpiceSimulation, .postLayoutComparison:
            "simulation-analysis"
        case .rtlVerification:
            "rtl-verification"
        case .dftExecution, .dftOracleCorrelation:
            "dft"
        case .processQualificationEvidenceBuild:
            "tool-qualification"
        case .physicalDesign, .physicalReview:
            "physical-design"
        case .profileSTA, .timingSTA, .timingSignalIntegrity:
            "timing-signoff"
        case .pdkDiscovery, .pdkValidation, .pdkCorpus, .pdkStandardView,
             .pdkRuleDeck, .pdkOracle:
            "pdk"
        case .releaseEvidenceAssembly, .releaseAuthorization, .releaseSignoff,
             .releaseTapeout:
            "release"
        case .electricalStandardLayoutImport, .electricalSignoff,
             .electricalSignoffCorpus, .electricalRepairRevision:
            "electrical-signoff"
        }
    }

    var operationHandlerIdentity: String {
        switch self {
        case .logicElaboration: "Xcircuite.LogicElaborationFlowStageExecutor"
        case .logicLowering: "Xcircuite.LogicLoweringFlowStageExecutor"
        case .logicSimulation: "Xcircuite.LogicSimulationFlowStageExecutor"
        case .powerIntent: "Xcircuite.PowerIntentFlowStageExecutor"
        case .layoutCommand: "Xcircuite.LayoutCommandFlowStageExecutor"
        case .nativeDRC: "Xcircuite.NativeDRCFlowStageExecutor"
        case .nativeLVS: "Xcircuite.NativeLVSFlowStageExecutor"
        case .pex: "Xcircuite.PEXFlowStageExecutor"
        case .profileSimulation: "Xcircuite.ProfileSimulationFlowStageExecutor"
        case .profileSTA: "Xcircuite.ProfileSTAFlowStageExecutor"
        case .coreSpiceSimulation: "Xcircuite.CoreSpiceSimulationFlowStageExecutor"
        case .postLayoutComparison: "Xcircuite.PostLayoutComparisonFlowStageExecutor"
        case .rtlVerification: "Xcircuite.RTLVerificationFlowStageExecutor"
        case .logicSynthesis: "Xcircuite.LogicSynthesisFlowStageExecutor"
        case .logicEquivalence: "Xcircuite.LogicEquivalenceFlowStageExecutor"
        case .logicEvidenceValidation: "Xcircuite.LogicEvidenceValidationFlowStageExecutor"
        case .dftExecution: "Xcircuite.DFTFlowStageExecutor"
        case .dftOracleCorrelation: "Xcircuite.DFTOracleCorrelationFlowStageExecutor"
        case .processQualificationEvidenceBuild:
            "Xcircuite.ProcessQualificationEvidenceBuildFlowStageExecutor"
        case .physicalDesign: "Xcircuite.PhysicalDesignFlowStageExecutor"
        case .physicalReview: "Xcircuite.PhysicalDesignReviewFlowStageExecutor"
        case .timingSTA: "Xcircuite.TimingSTAFlowStageExecutor"
        case .timingSignalIntegrity: "Xcircuite.TimingSignalIntegrityFlowStageExecutor"
        case .pdkDiscovery: "Xcircuite.PDKDiscoveryFlowStageExecutor"
        case .pdkValidation: "Xcircuite.PDKValidationFlowStageExecutor"
        case .pdkCorpus: "Xcircuite.PDKCorpusFlowStageExecutor"
        case .pdkStandardView: "Xcircuite.PDKStandardViewFlowStageExecutor"
        case .pdkRuleDeck: "Xcircuite.PDKRuleDeckFlowStageExecutor"
        case .pdkOracle: "Xcircuite.PDKOracleFlowStageExecutor"
        case .releaseEvidenceAssembly: "Xcircuite.ReleaseEvidenceAssemblyFlowStageExecutor"
        case .releaseAuthorization: "Xcircuite.ReleaseAuthorizationFlowStageExecutor"
        case .releaseSignoff: "Xcircuite.ReleaseSignoffFlowStageExecutor"
        case .releaseTapeout: "Xcircuite.ReleaseTapeoutFlowStageExecutor"
        case .electricalStandardLayoutImport:
            "Xcircuite.ElectricalStandardLayoutImportFlowStageExecutor"
        case .electricalSignoff: "Xcircuite.ElectricalSignoffFlowStageExecutor"
        case .electricalSignoffCorpus: "Xcircuite.ElectricalSignoffCorpusFlowStageExecutor"
        case .electricalRepairRevision: "Xcircuite.ElectricalRepairRevisionFlowStageExecutor"
        }
    }
}
