public enum XcircuiteDefaultPlanningTranslators {
    public static func make() -> [any XcircuitePlanningProblemTranslating] {
        [
            XcircuiteDesignIntentPlanningTranslator(),
            XcircuiteDRCPlanningTranslator(),
            XcircuiteLVSPlanningTranslator(),
            XcircuitePEXPlanningTranslator(),
            normalized(
                source: .simulationDiagnostic,
                family: "simulation",
                kinds: ["non-convergence", "parser", "model", "metric"]
            ),
            normalized(
                source: .logicDiagnostic,
                family: "logic",
                kinds: ["lowering", "synthesis", "simulation", "equivalence"]
            ),
            normalized(
                source: .rtlDiagnostic,
                family: "rtl",
                kinds: ["lint", "cdc", "rdc", "equivalence"]
            ),
            normalized(
                source: .dftDiagnostic,
                family: "dft",
                kinds: ["scan", "atpg", "bist", "oracle-correlation"]
            ),
            normalized(
                source: .physicalDiagnostic,
                family: "physical",
                kinds: [
                    "floorplan", "placement", "cts", "routing", "power",
                    "antenna", "dfm", "review",
                ]
            ),
            normalized(
                source: .timingDiagnostic,
                family: "timing",
                kinds: [
                    "setup", "hold", "slew", "capacitance",
                    "signal-integrity", "unconstrained-path",
                ]
            ),
            normalized(
                source: .electricalDiagnostic,
                family: "electrical",
                kinds: ["em", "ir-drop", "erc", "esd", "latch-up", "aging"]
            ),
            normalized(
                source: .releaseDiagnostic,
                family: "release",
                kinds: [
                    "evidence", "qualification", "approval", "retention",
                    "bundle",
                ]
            ),
        ]
    }

    private static func normalized(
        source: XcircuitePlanningProblemSource,
        family: String,
        kinds: Set<String>
    ) -> any XcircuitePlanningProblemTranslating {
        XcircuiteNormalizedDiagnosticPlanningTranslator(
            source: source,
            family: family,
            supportedDiagnosticKinds: kinds
        )
    }
}
