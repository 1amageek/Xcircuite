// swift-tools-version: 6.3
import PackageDescription

func releasedDependency(named name: String, exactVersion: Version) -> Package.Dependency {
    .package(
        url: "https://github.com/1amageek/\(name).git",
        exact: exactVersion
    )
}

let databaseFrameworkDependency: Package.Dependency = .package(
    url: "https://github.com/1amageek/database-framework.git",
    exact: "26.0809.1",
    traits: ["SQLite"]
)

let package = Package(
    name: "Xcircuite",
    platforms: [.macOS(.v26)],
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
        releasedDependency(
            named: "CircuiteFoundation",
            exactVersion: "26.812.0"
        ),
        .package(url: "https://github.com/1amageek/DesignDatabase.git", revision: "11df4ff7d905d642b5935defb3bc1fbcfefda038"),
        .package(url: "https://github.com/1amageek/LogicDesignDatabaseIntegration.git", revision: "7a6a6dc364f9d93fd040762693a550211d6301ff"),
        .package(url: "https://github.com/1amageek/PDKDesignDatabaseIntegration.git", revision: "c641f8764e0185722e52561c3c0b1772b22f2c62"),
        .package(url: "https://github.com/1amageek/StandardCellLibraryDesignDatabaseIntegration.git", revision: "dcdd1d5224ace1470b1d1bdfd25594280d6a13a6"),
        .package(url: "https://github.com/1amageek/CircuitDesignDatabaseIntegration.git", revision: "00ec3abf1d31c23e4063b3e12e4eab367ddd36ed"),
        .package(url: "https://github.com/1amageek/LayoutDesignDatabaseIntegration.git", revision: "5d2884cc04471c79ee9a525fff387e7d96cb511c"),
        .package(url: "https://github.com/1amageek/PhysicalDesignDatabaseIntegration.git", revision: "06812f89d813e069c970c502eb889bcaf0a1479c"),
        .package(url: "https://github.com/1amageek/ParasiticDesignDatabaseIntegration.git", revision: "aa318f1054797a4977dce59f542fe2d7d2196c2f"),
        .package(url: "https://github.com/1amageek/TimingDesignDatabaseIntegration.git", revision: "c1ed6ff9ebfd68b96113c9e9227d7edbb2bc5c27"),
        .package(url: "https://github.com/1amageek/DFTDesignDatabaseIntegration.git", revision: "caa580afdd511ea4c2f2729f0ce1dbf48d4031c5"),
        .package(url: "https://github.com/1amageek/EDAInteroperability.git", revision: "34b8476b284d827a1918e8ef50dbc215fe692ab9"),
        .package(url: "https://github.com/1amageek/ToolQualification.git", revision: "23ec40063c97417d0446e43dda9383308371f09a"),
        .package(url: "https://github.com/1amageek/DesignFlowKernel.git", revision: "04c3fbb3b8d3e144e974a51b6460fc12e576ca35"),
        .package(url: "https://github.com/1amageek/DRCEngine.git", revision: "dc29ff96621024e391bbd0d1191f0b44fde0a380"),
        .package(url: "https://github.com/1amageek/LVSEngine.git", revision: "b7b267d3136cf85e079317203f8f67d5b0a7b6ec"),
        .package(url: "https://github.com/1amageek/PEXEngine.git", revision: "6fdd2e1a6a8183e5e1196455bc8741063111206e"),
        .package(url: "https://github.com/1amageek/CoreSpice.git", revision: "fce8ca02194eabc63b4455f80070c1b8847a3377"),
        .package(url: "https://github.com/1amageek/swift-mask-data.git", revision: "b505ffd739b8fd4b8df9695423e9cdd4469b4f92"),
        .package(url: "https://github.com/1amageek/semiconductor-layout.git", revision: "17278fb7340e98a7af5a960766083c0e0c39f69b"),
        releasedDependency(
            named: "SignoffToolSupport",
            exactVersion: "26.812.0"
        ),
        .package(url: "https://github.com/1amageek/PDKKit.git", revision: "14f7b508dd8961ed4bfa6d6e29600fdc5c6ae9f5"),
        releasedDependency(
            named: "LogicDesign",
            exactVersion: "26.812.0"
        ),
        .package(url: "https://github.com/1amageek/TimingEngine.git", revision: "2c0e6df5ac88a2e331fbb41403e4d8265db64314"),
        .package(url: "https://github.com/1amageek/LogicEngine.git", revision: "670d079b074db094250d08661067a05fc44235dd"),
        .package(url: "https://github.com/1amageek/RTLVerificationEngine.git", revision: "3490c388ed9258916404b5ad29d48023e2d75e19"),
        .package(url: "https://github.com/1amageek/DFTEngine.git", revision: "c10576a1af7e1ed30d5d2ba6d7a04c08cc4f7398"),
        .package(url: "https://github.com/1amageek/PhysicalDesignEngine.git", revision: "abbac36c5fef6c87142b5a038d1f2dbbcc989fa1"),
        .package(url: "https://github.com/1amageek/ElectricalSignoffEngine.git", revision: "dbc15126267b70d5ea4b1fa965bf9a61b5b78ef5"),
        .package(url: "https://github.com/1amageek/ReleaseEngine.git", revision: "feb25fa71b4a6e026df5fbcf7ba2cf099a6a0d20"),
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
                .product(name: "PDKStandardViews", package: "PDKKit"),
                .product(name: "PDKValidation", package: "PDKKit"),
                .product(name: "LogicDesign", package: "LogicDesign"),
                .product(name: "LogicIR", package: "LogicDesign"),
                .product(name: "PowerIntent", package: "LogicDesign"),
                .product(name: "SystemVerilogFrontend", package: "LogicDesign"),
                .product(name: "TimingEngine", package: "TimingEngine"),
                .product(name: "STAEngine", package: "TimingEngine"),
                .product(name: "SignalIntegrityEngine", package: "TimingEngine"),
                .product(name: "TimingCore", package: "TimingEngine"),
                .product(name: "LogicEngine", package: "LogicEngine"),
                .product(name: "LogicEngineCore", package: "LogicEngine"),
                .product(name: "LogicLowering", package: "LogicEngine"),
                .product(name: "LogicSimulation", package: "LogicEngine"),
                .product(name: "LogicSynthesis", package: "LogicEngine"),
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
            exclude: ["DESIGN.md", "TimingSTA/DESIGN.md", "PEX/DESIGN.md", "LayoutCommand/DESIGN.md", "ElectricalStandardLayout/DESIGN.md", "PhysicalStageImport/DESIGN.md"]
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
            ],
            exclude: ["DESIGN.md"],
            resources: [.copy("../XcircuiteTests/Fixtures/PDKKit")]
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
                .product(
                    name: "LogicDesignDatabaseSchema",
                    package: "LogicDesignDatabaseIntegration"
                ),
                .product(name: "PowerIntent", package: "LogicDesign"),
                .product(name: "SystemVerilogFrontend", package: "LogicDesign"),
                .product(name: "LogicEngineCore", package: "LogicEngine"),
                .product(name: "LogicLowering", package: "LogicEngine"),
                .product(name: "LogicSimulation", package: "LogicEngine"),
                .product(name: "LogicSynthesis", package: "LogicEngine"),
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
