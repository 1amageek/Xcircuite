// swift-tools-version: 6.4
import PackageDescription

let databaseFrameworkDependency: Package.Dependency = .package(
    url: "https://github.com/1amageek/database-framework.git",
    exact: "26.0809.1",
    traits: ["SQLite"]
)

let package = Package(
    name: "Xcircuite",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "Xcircuite", targets: ["Xcircuite"]),
        .library(
            name: "XcircuiteDatabaseProviders",
            targets: ["XcircuiteDatabaseProviders"]
        ),
        .library(name: "XcircuiteFlowCLISupport", targets: ["XcircuiteFlowCLISupport"]),
        .executable(name: "xcircuite-flow", targets: ["XcircuiteFlowCLI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/1amageek/CircuiteFoundation.git", revision: "c952ac5ebe3c21bf0cbd6d6ac239130efd732b3a"),
        .package(url: "https://github.com/1amageek/DesignDatabase.git", revision: "711d92a028689b983d082ca5030608e6caa81650"),
        .package(url: "https://github.com/1amageek/LogicDesignDatabaseIntegration.git", revision: "ba00c639fde362a009b13e75ec7783f151388801"),
        .package(url: "https://github.com/1amageek/PDKDesignDatabaseIntegration.git", revision: "b33fe251b490938dc10d5052e524307e1ec11aeb"),
        .package(url: "https://github.com/1amageek/StandardCellLibraryDesignDatabaseIntegration.git", revision: "e0033a865a8ccb84d8b9d298dd0d735c5886bcf3"),
        .package(url: "https://github.com/1amageek/CircuitDesignDatabaseIntegration.git", revision: "d8176a23f411e6bc984429b005abaa7b4315dc5c"),
        .package(url: "https://github.com/1amageek/LayoutDesignDatabaseIntegration.git", revision: "6cc8da5b1c8d41986976b0b8447ca912fd53cc8f"),
        .package(url: "https://github.com/1amageek/PhysicalDesignDatabaseIntegration.git", revision: "41823480cd878cb9f14650015839686f74e09276"),
        .package(url: "https://github.com/1amageek/ParasiticDesignDatabaseIntegration.git", revision: "47138a9b9dc0a9cc5012cdf286a38a95d61fd374"),
        .package(url: "https://github.com/1amageek/TimingDesignDatabaseIntegration.git", revision: "5747aaf352d09411e6a0eabafe67557873d5e774"),
        .package(url: "https://github.com/1amageek/DFTDesignDatabaseIntegration.git", revision: "ed92d49c7e5e36a4c5406e713527f272eda8f772"),
        .package(url: "https://github.com/1amageek/EDAInteroperability.git", revision: "4a943882f45c21e618940c73d455c00fd3e05275"),
        .package(url: "https://github.com/1amageek/ToolQualification.git", revision: "4a2f804b9b1fe8a5f8e828c60832a9fd39668810"),
        .package(url: "https://github.com/1amageek/DesignFlowKernel.git", revision: "cd46fe109eb70dfed1df296e918d64136e5620d9"),
        .package(url: "https://github.com/1amageek/DRCEngine.git", revision: "0b8db0b2de8609cd5c8e6030564c73fe8defb168"),
        .package(url: "https://github.com/1amageek/LVSEngine.git", revision: "21063849afb4939676d1c91c862878214eb111eb"),
        .package(url: "https://github.com/1amageek/PEXEngine.git", revision: "ad62c03f7798450ae22d93e2509b18301ed83a27"),
        .package(url: "https://github.com/1amageek/CoreSpice.git", revision: "166078cdf65b49216e03b4f0d8b2c67fc0524e3b"),
        .package(url: "https://github.com/1amageek/swift-mask-data.git", revision: "66883a8f6fa31f843ab64ec37906535d4860f85f"),
        .package(url: "https://github.com/1amageek/semiconductor-layout.git", revision: "dcda8621a403be43cf0bb2816782b4153ebb8528"),
        .package(url: "https://github.com/1amageek/SignoffToolSupport.git", revision: "9cca85eb46bdec65d5c054d43a9f00a892490160"),
        .package(url: "https://github.com/1amageek/PDKKit.git", revision: "a5e79fb28774ca489078d3855af5dbb7dc3f3aef"),
        .package(url: "https://github.com/1amageek/LogicDesign.git", revision: "1a19e56b48860e291e6f9ac5d0abbbfd9ee40562"),
        .package(url: "https://github.com/1amageek/TimingEngine.git", revision: "19a544fe07b992e1bf2240540a3ec6984a6d7e6d"),
        .package(url: "https://github.com/1amageek/LogicEngine.git", revision: "475d8a2f7fcdef4424cc15842cdea721c71302ca"),
        .package(url: "https://github.com/1amageek/RTLVerificationEngine.git", revision: "16075f2e34111eb69c0b1389a3e3cd851a3f6452"),
        .package(url: "https://github.com/1amageek/DFTEngine.git", revision: "46c2747d11fd90ee726586b08842f1f0abbb9783"),
        .package(url: "https://github.com/1amageek/PhysicalDesignEngine.git", revision: "93d3c6385c39db1501893748c345420266318194"),
        .package(url: "https://github.com/1amageek/ElectricalSignoffEngine.git", revision: "a9ba154227114c091263f354eac072ba2a4a9d8a"),
        .package(url: "https://github.com/1amageek/ReleaseEngine.git", revision: "479088d28b3e341bde8d41093a1f9ff1ad57aed5"),
        databaseFrameworkDependency,
    ],
    targets: [
        .target(
            name: "XcircuiteDatabaseProviders",
            dependencies: [
                .product(name: "DesignDatabaseCore", package: "DesignDatabase"),
                .product(name: "DesignDatabaseRuntime", package: "DesignDatabase"),
                .product(name: "Database", package: "database-framework"),
            ],
            exclude: ["DESIGN.md"]
        ),
        .target(
            name: "Xcircuite",
            dependencies: [
                .product(name: "CircuiteFoundation", package: "CircuiteFoundation"),
                .product(name: "CircuiteFoundationCrypto", package: "CircuiteFoundation"),
                .product(name: "CircuiteFoundationFoundation", package: "CircuiteFoundation"),
                .product(name: "CircuiteFoundationFileSystem", package: "CircuiteFoundation"),
                .product(name: "DesignDatabaseCore", package: "DesignDatabase"),
                .product(name: "DesignDatabaseRuntime", package: "DesignDatabase"),
                .product(
                    name: "LogicDesignDatabaseSchema",
                    package: "LogicDesignDatabaseIntegration"
                ),
                .product(
                    name: "LogicDesignDatabaseRuntimeAdapter",
                    package: "LogicDesignDatabaseIntegration"
                ),
                .product(
                    name: "PDKDesignDatabaseSchema",
                    package: "PDKDesignDatabaseIntegration"
                ),
                .product(
                    name: "PDKDesignDatabaseRuntimeAdapter",
                    package: "PDKDesignDatabaseIntegration"
                ),
                .product(
                    name: "StandardCellLibraryDesignDatabaseRuntimeAdapter",
                    package: "StandardCellLibraryDesignDatabaseIntegration"
                ),
                .product(
                    name: "CircuitDesignDatabaseRuntimeAdapter",
                    package: "CircuitDesignDatabaseIntegration"
                ),
                .product(
                    name: "CircuitDesignDatabaseSchema",
                    package: "CircuitDesignDatabaseIntegration"
                ),
                .product(
                    name: "LayoutDesignDatabaseRuntimeAdapter",
                    package: "LayoutDesignDatabaseIntegration"
                ),
                .product(
                    name: "LayoutDesignDatabaseSchema",
                    package: "LayoutDesignDatabaseIntegration"
                ),
                .product(
                    name: "PhysicalDesignDatabaseSchema",
                    package: "PhysicalDesignDatabaseIntegration"
                ),
                .product(
                    name: "PhysicalDesignDatabaseRuntimeAdapter",
                    package: "PhysicalDesignDatabaseIntegration"
                ),
                .product(
                    name: "ParasiticDesignDatabaseRuntimeAdapter",
                    package: "ParasiticDesignDatabaseIntegration"
                ),
                .product(
                    name: "TimingDesignDatabaseRuntimeAdapter",
                    package: "TimingDesignDatabaseIntegration"
                ),
                .product(
                    name: "TimingDesignDatabaseSchema",
                    package: "TimingDesignDatabaseIntegration"
                ),
                .product(
                    name: "DFTDesignDatabaseRuntimeAdapter",
                    package: "DFTDesignDatabaseIntegration"
                ),
                .product(
                    name: "DFTDesignDatabaseSchema",
                    package: "DFTDesignDatabaseIntegration"
                ),
                .product(
                    name: "StandardCellLibraryDesignDatabaseSchema",
                    package: "StandardCellLibraryDesignDatabaseIntegration"
                ),
                .product(
                    name: "OpenDBDesignDatabaseRuntimeAdapter",
                    package: "EDAInteroperability"
                ),
                .product(name: "Database", package: "database-framework"),
                .product(name: "ToolQualification", package: "ToolQualification"),
                .product(name: "DesignFlowKernel", package: "DesignFlowKernel"),
                .product(name: "DRCEngine", package: "DRCEngine"),
                .product(name: "LVSEngine", package: "LVSEngine"),
                .product(name: "PEXEngine", package: "PEXEngine"),
                .product(name: "CoreSpice", package: "CoreSpice"),
                .product(name: "CoreSpiceIO", package: "CoreSpice"),
                .product(name: "CoreSpiceDiodeContracts", package: "CoreSpice"),
                .product(name: "CoreSpiceEvaluationContracts", package: "CoreSpice"),
                .product(name: "CoreSpiceMOSResolution", package: "CoreSpice"),
                .product(name: "LayoutCore", package: "semiconductor-layout"),
                .product(name: "LayoutTech", package: "semiconductor-layout"),
                .product(name: "LayoutIO", package: "semiconductor-layout"),
                .product(name: "LayoutVerify", package: "semiconductor-layout"),
                .product(name: "TechIR", package: "swift-mask-data"),
                .product(name: "DEF", package: "swift-mask-data"),
                .product(name: "LayoutIR", package: "swift-mask-data"),
                .product(name: "LEF", package: "swift-mask-data"),
                .product(name: "GDSII", package: "swift-mask-data"),
                .product(name: "LayoutCommands", package: "semiconductor-layout"),
                .product(name: "SignoffToolSupport", package: "SignoffToolSupport"),
                .product(name: "PDKKit", package: "PDKKit"),
                .product(name: "PDKCore", package: "PDKKit"),
                .product(name: "PDKDiscovery", package: "PDKKit"),
                .product(name: "PDKSourceCapture", package: "PDKKit"),
                .product(name: "PDKProfileAdmission", package: "PDKKit"),
                .product(name: "PDKSpiceProfileInspection", package: "PDKKit"),
                .product(name: "PDKStandardViews", package: "PDKKit"),
                .product(name: "PDKValidation", package: "PDKKit"),
                .product(name: "LogicDesign", package: "LogicDesign"),
                .product(name: "LogicIR", package: "LogicDesign"),
                .product(name: "LogicDesignSerialization", package: "LogicDesign"),
                .product(name: "PowerIntent", package: "LogicDesign"),
                .product(name: "TimingEngine", package: "TimingEngine"),
                .product(name: "STAEngine", package: "TimingEngine"),
                .product(name: "TimingPDKProfileInspection", package: "TimingEngine"),
                .product(name: "SignalIntegrityEngine", package: "TimingEngine"),
                .product(name: "TimingCore", package: "TimingEngine"),
                .product(name: "LogicEngine", package: "LogicEngine"),
                .product(name: "LogicEngineCore", package: "LogicEngine"),
                .product(name: "LogicEngineRuntime", package: "LogicEngine"),
                .product(name: "LogicKernelCore", package: "LogicDesign"),
                .product(name: "LogicEvidence", package: "LogicEngine"),
                .product(name: "RTLVerificationEngine", package: "RTLVerificationEngine"),
                .product(name: "RTLVerificationCore", package: "RTLVerificationEngine"),
                .product(name: "DFTCore", package: "DFTEngine"),
                .product(name: "DFTEngine", package: "DFTEngine"),
                .product(name: "ATPGEngine", package: "DFTEngine"),
                .product(name: "PhysicalDesignEngine", package: "PhysicalDesignEngine"),
                .product(name: "PhysicalDesignCore", package: "PhysicalDesignEngine"),
                .product(name: "ElectricalSignoffCore", package: "ElectricalSignoffEngine"),
                .product(name: "ElectricalSignoffEngine", package: "ElectricalSignoffEngine"),
                .product(name: "ElectricalSignoffEvidence", package: "ElectricalSignoffEngine"),
                .product(name: "ReleaseEngine", package: "ReleaseEngine"),
                .product(name: "ReleaseCore", package: "ReleaseEngine"),
                .product(name: "SignoffEngine", package: "ReleaseEngine"),
                .product(name: "TapeoutEngine", package: "ReleaseEngine"),
            ],
            exclude: ["DESIGN.md", "TimingSTA/DESIGN.md", "PEX/DESIGN.md", "LayoutCommand/DESIGN.md", "ElectricalStandardLayout/DESIGN.md", "PhysicalStageImport/DESIGN.md", "ProfileExecution/DESIGN.md", "ReleaseExactFacts/DESIGN.md", "ActualCellStages/DESIGN.md"]
        ),
        .target(
            name: "XcircuiteFlowCLISupport",
            dependencies: [
                "Xcircuite",
                "XcircuiteDatabaseProviders",
                .product(name: "CircuiteFoundation", package: "CircuiteFoundation"),
                .product(
                    name: "CircuiteFoundationCrypto",
                    package: "CircuiteFoundation"
                ),
                .product(
                    name: "CircuiteFoundationFileSystem",
                    package: "CircuiteFoundation"
                ),
                .product(name: "DesignDatabaseCore", package: "DesignDatabase"),
                .product(name: "DesignDatabaseService", package: "DesignDatabase"),
                .product(name: "DesignFlowKernel", package: "DesignFlowKernel"),
                .product(name: "ReleaseCore", package: "ReleaseEngine"),
            ],
            exclude: ["DESIGN.md"]
        ),
        .executableTarget(
            name: "XcircuiteFlowCLI",
            dependencies: ["XcircuiteFlowCLISupport"]
        ),
        .target(
            name: "PhysicalInverterTestSupport",
            dependencies: [
                .product(name: "LayoutAutoGen", package: "semiconductor-layout"),
                .product(name: "LayoutCore", package: "semiconductor-layout"),
                .product(name: "LayoutIO", package: "semiconductor-layout"),
                .product(name: "LayoutTech", package: "semiconductor-layout"),
            ],
            path: "Tests/PhysicalInverterTestSupport",
            exclude: ["DESIGN.md"]
        ),
        .target(
            name: "PhysicalInverterCharacterizationSupport",
            dependencies: [
                "PhysicalInverterTestSupport",
                .product(name: "CoreSpice", package: "CoreSpice"),
                .product(name: "CoreSpiceIO", package: "CoreSpice"),
            ],
            path: "Tests/PhysicalInverterCharacterizationSupport",
            exclude: ["DESIGN.md"]
        ),
        .target(
            name: "PhysicalInverterElectricalTestSupport",
            dependencies: [
                .product(name: "CircuiteFoundation", package: "CircuiteFoundation"),
                .product(name: "PEXCore", package: "PEXEngine"),
            ],
            path: "Tests/PhysicalInverterElectricalTestSupport",
            exclude: ["DESIGN.md"]
        ),
        .testTarget(
            name: "PhysicalInverterCharacterizationTests",
            dependencies: [
                "PhysicalInverterCharacterizationSupport",
                "PhysicalInverterTestSupport",
                .product(name: "CoreSpice", package: "CoreSpice"),
                .product(name: "CoreSpiceIO", package: "CoreSpice"),
                .product(name: "TimingCore", package: "TimingEngine"),
            ],
            exclude: ["DESIGN.md"]
        ),
        .testTarget(
            name: "PhysicalInverterElectricalFlowTests",
            dependencies: [
                "PhysicalInverterElectricalTestSupport",
                "PhysicalInverterTestSupport",
                "PhysicalInverterCharacterizationSupport",
                "Xcircuite",
                .product(name: "CircuiteFoundation", package: "CircuiteFoundation"),
                .product(name: "DesignFlowKernel", package: "DesignFlowKernel"),
                .product(name: "ToolQualification", package: "ToolQualification"),
                .product(name: "LayoutCore", package: "semiconductor-layout"),
                .product(name: "LayoutTech", package: "semiconductor-layout"),
                .product(name: "LayoutIO", package: "semiconductor-layout"),
                .product(name: "LayoutVerify", package: "semiconductor-layout"),
                .product(name: "PEXCore", package: "PEXEngine"),
                .product(name: "PEXNative", package: "PEXEngine"),
                .product(name: "PEXParsers", package: "PEXEngine"),
                .product(name: "TimingCore", package: "TimingEngine"),
                .product(name: "STAEngine", package: "TimingEngine"),
                .product(name: "PDKCore", package: "PDKKit"),
            ],
            exclude: ["DESIGN.md"]
        ),
        .testTarget(
            name: "PhysicalInverterPhysicalCandidateFlowTests",
            dependencies: [
                "PhysicalInverterElectricalTestSupport",
                "PhysicalInverterTestSupport",
                "PhysicalInverterCharacterizationSupport",
                "Xcircuite",
                "XcircuiteDatabaseProviders",
                .product(name: "CircuiteFoundationCrypto", package: "CircuiteFoundation"),
                .product(name: "LayoutLVSExtraction", package: "semiconductor-layout"),
                .product(name: "LogicIR", package: "LogicDesign"),
                .product(name: "LogicDesignSerialization", package: "LogicDesign"),
                .product(name: "PhysicalDesignCore", package: "PhysicalDesignEngine"),
                .product(name: "DRCEngine", package: "DRCEngine"),
                .product(name: "LVSEngine", package: "LVSEngine"),
                .product(name: "PDKStandardViews", package: "PDKKit"),
                .product(name: "DesignDatabaseCore", package: "DesignDatabase"),
                .product(name: "DesignDatabaseRuntime", package: "DesignDatabase"),
                .product(name: "LogicDesignDatabaseSchema", package: "LogicDesignDatabaseIntegration"),
                .product(name: "PDKDesignDatabaseSchema", package: "PDKDesignDatabaseIntegration"),
                .product(name: "StandardCellLibraryDesignDatabaseSchema", package: "StandardCellLibraryDesignDatabaseIntegration"),
                .product(name: "PhysicalDesignDatabaseSchema", package: "PhysicalDesignDatabaseIntegration"),
                .product(name: "PhysicalDesignDatabaseRuntimeAdapter", package: "PhysicalDesignDatabaseIntegration"),
                .product(name: "CircuiteFoundation", package: "CircuiteFoundation"),
                .product(name: "SignoffToolSupport", package: "SignoffToolSupport"),
                .product(name: "DesignFlowKernel", package: "DesignFlowKernel"),
                .product(name: "ToolQualification", package: "ToolQualification"),
                .product(name: "LayoutCore", package: "semiconductor-layout"),
                .product(name: "LayoutTech", package: "semiconductor-layout"),
                .product(name: "LayoutIO", package: "semiconductor-layout"),
                .product(name: "LayoutVerify", package: "semiconductor-layout"),
                .product(name: "PEXCore", package: "PEXEngine"),
                .product(name: "PEXNative", package: "PEXEngine"),
                .product(name: "PEXParsers", package: "PEXEngine"),
                .product(name: "TimingCore", package: "TimingEngine"),
                .product(name: "STAEngine", package: "TimingEngine"),
                .product(name: "PDKCore", package: "PDKKit"),
            ],
            exclude: ["DESIGN.md"]
        ),
        .testTarget(
            name: "ReleaseTimingScopeAdmissionTests",
            dependencies: [
                "Xcircuite",
                .product(name: "CircuiteFoundation", package: "CircuiteFoundation"),
                .product(name: "CircuiteFoundationCrypto", package: "CircuiteFoundation"),
                .product(name: "CircuiteFoundationFoundation", package: "CircuiteFoundation"),
                .product(name: "DesignFlowKernel", package: "DesignFlowKernel"),
                .product(name: "TimingCore", package: "TimingEngine"),
                .product(name: "STAEngine", package: "TimingEngine"),
                .product(name: "SignalIntegrityEngine", package: "TimingEngine"),
                .product(name: "ToolQualification", package: "ToolQualification"),
                .product(name: "ReleaseCore", package: "ReleaseEngine"),
                .product(name: "SignoffEngine", package: "ReleaseEngine"),
                .product(name: "PDKCore", package: "PDKKit"),
                .product(name: "LogicIR", package: "LogicDesign"),
                .product(name: "LogicDesignSerialization", package: "LogicDesign"),
            ],
            exclude: ["DESIGN.md"]
        ),
        .testTarget(
            name: "XcircuiteDatabaseProvidersTests",
            dependencies: [
                "XcircuiteDatabaseProviders",
                .product(name: "CircuiteFoundation", package: "CircuiteFoundation"),
                .product(name: "CircuiteFoundationCrypto", package: "CircuiteFoundation"),
                .product(name: "Database", package: "database-framework"),
                .product(name: "DesignDatabaseCore", package: "DesignDatabase"),
                .product(name: "DesignDatabaseRuntime", package: "DesignDatabase"),
            ],
            exclude: ["DESIGN.md"]
        ),
        .testTarget(
            name: "PDKIdentityHandoffTests",
            dependencies: [
                "Xcircuite",
                .product(name: "CircuiteFoundation", package: "CircuiteFoundation"),
                .product(name: "DesignFlowKernel", package: "DesignFlowKernel"),
                .product(name: "ToolQualification", package: "ToolQualification"),
                .product(name: "PDKCore", package: "PDKKit"),
                .product(name: "PDKDiscovery", package: "PDKKit"),
                .product(name: "PDKSourceCapture", package: "PDKKit"),
                .product(name: "PDKDesignDatabaseSchema", package: "PDKDesignDatabaseIntegration"),
                .product(name: "PDKValidation", package: "PDKKit"),
                .product(name: "PDKStandardViews", package: "PDKKit"),
                .product(name: "PhysicalDesignCore", package: "PhysicalDesignEngine"),
                .product(name: "LogicIR", package: "LogicDesign"),
                .product(name: "LogicDesignSerialization", package: "LogicDesign"),
            ],
            exclude: ["DESIGN.md"],
            resources: [.copy("../XcircuiteTests/Fixtures/PDKKit")]
        ),
        .testTarget(
            name: "ProfileExecutionTests",
            dependencies: [
                "Xcircuite", "XcircuiteFlowCLISupport", "XcircuiteDatabaseProviders",
                .product(name: "CircuiteFoundation", package: "CircuiteFoundation"),
                .product(name: "CircuiteFoundationCrypto", package: "CircuiteFoundation"),
                .product(name: "DesignFlowKernel", package: "DesignFlowKernel"),
                .product(name: "DesignDatabaseCore", package: "DesignDatabase"),
                .product(name: "DesignDatabaseRuntime", package: "DesignDatabase"),
                .product(name: "Database", package: "database-framework"),
                .product(name: "ToolQualification", package: "ToolQualification"),
                .product(name: "CoreSpice", package: "CoreSpice"),
                .product(name: "CoreSpiceIO", package: "CoreSpice"),
                .product(name: "CoreSpiceEvaluationContracts", package: "CoreSpice"),
                .product(name: "CoreSpiceDiodeContracts", package: "CoreSpice"),
                .product(name: "PDKCore", package: "PDKKit"),
                .product(name: "PDKProfileAdmission", package: "PDKKit"),
                .product(name: "PDKSourceCapture", package: "PDKKit"),
                .product(name: "PDKSpiceProfileInspection", package: "PDKKit"),
                .product(name: "PDKDesignDatabaseSchema", package: "PDKDesignDatabaseIntegration"),
                .product(name: "PDKDesignDatabaseRuntimeAdapter", package: "PDKDesignDatabaseIntegration"),
                .product(name: "STAEngine", package: "TimingEngine"),
                .product(name: "TimingCore", package: "TimingEngine"),
                .product(name: "TimingPDKProfileInspection", package: "TimingEngine"),
            ],
            exclude: ["DESIGN.md"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "XcircuiteTests",
            dependencies: [
                "PhysicalInverterTestSupport",
                "Xcircuite",
                "XcircuiteFlowCLISupport",
                .product(name: "CircuiteFoundation", package: "CircuiteFoundation"),
                .product(name: "CircuiteFoundationCrypto", package: "CircuiteFoundation"),
                .product(
                    name: "CircuiteFoundationFoundation",
                    package: "CircuiteFoundation"
                ),
                .product(name: "CircuiteFoundationFileSystem", package: "CircuiteFoundation"),
                .product(name: "DesignDatabaseCore", package: "DesignDatabase"),
                .product(name: "DesignDatabaseRuntime", package: "DesignDatabase"),
                .product(name: "DesignDatabaseService", package: "DesignDatabase"),
                .product(
                    name: "CircuitDesignDatabaseSchema",
                    package: "CircuitDesignDatabaseIntegration"
                ),
                .product(
                    name: "CircuitDesignDatabaseRuntimeAdapter",
                    package: "CircuitDesignDatabaseIntegration"
                ),
                .product(name: "CoreSpiceIR", package: "CoreSpice"),
                "XcircuiteDatabaseProviders",
                .product(name: "Database", package: "database-framework"),
                .product(name: "DRCEngine", package: "DRCEngine"),
                .product(name: "LVSEngine", package: "LVSEngine"),
                .product(name: "PEXEngine", package: "PEXEngine"),
                .product(name: "PEXNative", package: "PEXEngine"),
                .product(name: "CoreSpice", package: "CoreSpice"),
                .product(name: "DesignFlowKernel", package: "DesignFlowKernel"),
                .product(name: "ToolQualification", package: "ToolQualification"),
                .product(name: "RTLVerificationEngine", package: "RTLVerificationEngine"),
                .product(name: "RTLVerificationCore", package: "RTLVerificationEngine"),
                .product(name: "LogicIR", package: "LogicDesign"),
                .product(name: "LogicDesignSerialization", package: "LogicDesign"),
                .product(
                    name: "LogicDesignDatabaseSchema",
                    package: "LogicDesignDatabaseIntegration"
                ),
                .product(name: "PowerIntent", package: "LogicDesign"),
                .product(name: "LogicEngineCore", package: "LogicEngine"),
                .product(name: "LogicEngineRuntime", package: "LogicEngine"),
                .product(name: "LogicKernelCore", package: "LogicDesign"),
                .product(name: "LogicEvidence", package: "LogicEngine"),
                .product(name: "PhysicalDesignCore", package: "PhysicalDesignEngine"),
                .product(name: "DFTCore", package: "DFTEngine"),
                .product(
                    name: "DFTDesignDatabaseSchema",
                    package: "DFTDesignDatabaseIntegration"
                ),
                .product(
                    name: "DFTDesignDatabaseRuntimeAdapter",
                    package: "DFTDesignDatabaseIntegration"
                ),
                .product(
                    name: "LogicDesignDatabaseRuntimeAdapter",
                    package: "LogicDesignDatabaseIntegration"
                ),
                .product(
                    name: "PDKDesignDatabaseRuntimeAdapter",
                    package: "PDKDesignDatabaseIntegration"
                ),
                .product(
                    name: "StandardCellLibraryDesignDatabaseRuntimeAdapter",
                    package: "StandardCellLibraryDesignDatabaseIntegration"
                ),
                .product(
                    name: "LayoutDesignDatabaseSchema",
                    package: "LayoutDesignDatabaseIntegration"
                ),
                .product(
                    name: "LayoutDesignDatabaseRuntimeAdapter",
                    package: "LayoutDesignDatabaseIntegration"
                ),
                .product(
                    name: "PhysicalDesignDatabaseSchema",
                    package: "PhysicalDesignDatabaseIntegration"
                ),
                .product(
                    name: "PhysicalDesignDatabaseRuntimeAdapter",
                    package: "PhysicalDesignDatabaseIntegration"
                ),
                .product(
                    name: "ParasiticDesignDatabaseSchema",
                    package: "ParasiticDesignDatabaseIntegration"
                ),
                .product(
                    name: "ParasiticDesignDatabaseRuntimeAdapter",
                    package: "ParasiticDesignDatabaseIntegration"
                ),
                .product(
                    name: "TimingDesignDatabaseSchema",
                    package: "TimingDesignDatabaseIntegration"
                ),
                .product(
                    name: "TimingDesignDatabaseRuntimeAdapter",
                    package: "TimingDesignDatabaseIntegration"
                ),
                .product(name: "PEXCore", package: "PEXEngine"),
                .product(name: "PDKCore", package: "PDKKit"),
                .product(
                    name: "PDKDesignDatabaseSchema",
                    package: "PDKDesignDatabaseIntegration"
                ),
                .product(name: "PDKDiscovery", package: "PDKKit"),
                .product(name: "PDKSourceCapture", package: "PDKKit"),
                .product(name: "PDKStandardViews", package: "PDKKit"),
                .product(name: "PDKValidation", package: "PDKKit"),
                .product(
                    name: "StandardCellLibraryDesignDatabaseSchema",
                    package: "StandardCellLibraryDesignDatabaseIntegration"
                ),
                .product(name: "TimingCore", package: "TimingEngine"),
                .product(name: "LayoutAutoGen", package: "semiconductor-layout"),
                .product(name: "LayoutLVSExtraction", package: "semiconductor-layout"),
                .product(name: "LayoutCore", package: "semiconductor-layout"),
                .product(name: "LayoutVerify", package: "semiconductor-layout"),
                .product(name: "MaskGeometry", package: "swift-mask-data"),
                .product(name: "LayoutIR", package: "swift-mask-data"),
                .product(name: "LEF", package: "swift-mask-data"),
                .product(name: "DEF", package: "swift-mask-data"),
                .product(name: "PhysicalDesignEngine", package: "PhysicalDesignEngine"),
                .product(name: "LayoutIO", package: "semiconductor-layout"),
                .product(name: "LayoutTech", package: "semiconductor-layout"),
                .product(name: "ElectricalSignoffCore", package: "ElectricalSignoffEngine"),
                .product(name: "ElectricalSignoffEngine", package: "ElectricalSignoffEngine"),
                .product(name: "ElectricalSignoffEvidence", package: "ElectricalSignoffEngine"),
                .product(name: "ReleaseCore", package: "ReleaseEngine"),
                .product(name: "SignoffEngine", package: "ReleaseEngine"),
                .product(name: "TapeoutEngine", package: "ReleaseEngine"),
            ],
            resources: [
                .copy("Fixtures"),
            ]
        ),
    ]
)
