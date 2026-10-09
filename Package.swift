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
        .package(url: "https://github.com/1amageek/CircuiteFoundation.git", revision: "ae88104c556f5802819713ed741f5b2fffffc2d9"),
        .package(url: "https://github.com/1amageek/DesignDatabase.git", revision: "11df4ff7d905d642b5935defb3bc1fbcfefda038"),
        .package(url: "https://github.com/1amageek/LogicDesignDatabaseIntegration.git", revision: "20077f5a8a11b026289e0e4b4588e7afcd883fa6"),
        .package(url: "https://github.com/1amageek/PDKDesignDatabaseIntegration.git", revision: "19fef4030b3be4cd2cec542cc42c0a3e6de5d53d"),
        .package(url: "https://github.com/1amageek/StandardCellLibraryDesignDatabaseIntegration.git", revision: "65d05c169d2fbe7730169a29974986acd7b02bd2"),
        .package(url: "https://github.com/1amageek/CircuitDesignDatabaseIntegration.git", revision: "92b0a6ac466e5d2216005ca6bceeb461f048d524"),
        .package(url: "https://github.com/1amageek/LayoutDesignDatabaseIntegration.git", revision: "e51bce53a32178a947ff1eed46ac89ecbaab308b"),
        .package(url: "https://github.com/1amageek/PhysicalDesignDatabaseIntegration.git", revision: "26df363477981351bf55393d26c0fbaf25d9e15f"),
        .package(url: "https://github.com/1amageek/ParasiticDesignDatabaseIntegration.git", revision: "0f57a62e20f169e50228109b20d2dd8dfa621435"),
        .package(url: "https://github.com/1amageek/TimingDesignDatabaseIntegration.git", revision: "385c4277bf4960a71dff5948523e3b7b63322fad"),
        .package(url: "https://github.com/1amageek/DFTDesignDatabaseIntegration.git", revision: "58c85644517e23fe8ab214e093b2cee1a10fbefe"),
        .package(url: "https://github.com/1amageek/EDAInteroperability.git", revision: "34292de86abd3517e28166b95c7dff8957a5927f"),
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
        .package(url: "https://github.com/1amageek/PDKKit.git", revision: "82376ee435c753af524c2c58e904d98665c8c7cb"),
        .package(url: "https://github.com/1amageek/LogicDesign.git", revision: "d13cebf1454e124a352f87186a22a70ef47d99a5"),
        .package(url: "https://github.com/1amageek/TimingEngine.git", revision: "98a4f62c7186c955521e09fcf424b6ef8d217555"),
        .package(url: "https://github.com/1amageek/LogicEngine.git", revision: "546defe07527da564e8027de0df85d483bfff73b"),
        .package(url: "https://github.com/1amageek/RTLVerificationEngine.git", revision: "a36c512e9e2939d4614449dd40bc16a2ed1c3c33"),
        .package(url: "https://github.com/1amageek/DFTEngine.git", revision: "2e6047c7dcefe9407cb9a0f65f31a62423dc72fd"),
        .package(url: "https://github.com/1amageek/PhysicalDesignEngine.git", revision: "8230fb91863065abed71a71e37ffebccb2c79d0b"),
        .package(url: "https://github.com/1amageek/ElectricalSignoffEngine.git", revision: "92c89232db9aa1d74a6e890976faae0f2a1f4c40"),
        .package(url: "https://github.com/1amageek/ReleaseEngine.git", revision: "ad00f0906306115f39f10bee2a237abd221a65b9"),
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
                .product(name: "PDKProfileAdmission", package: "PDKKit"),
                .product(name: "PDKSpiceProfileInspection", package: "PDKKit"),
                .product(name: "PDKStandardViews", package: "PDKKit"),
                .product(name: "PDKValidation", package: "PDKKit"),
                .product(name: "LogicDesign", package: "LogicDesign"),
                .product(name: "LogicIR", package: "LogicDesign"),
                .product(name: "PowerIntent", package: "LogicDesign"),
                .product(name: "SystemVerilogFrontend", package: "LogicDesign"),
                .product(name: "TimingEngine", package: "TimingEngine"),
                .product(name: "STAEngine", package: "TimingEngine"),
                .product(name: "TimingPDKProfileInspection", package: "TimingEngine"),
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
            exclude: ["DESIGN.md", "TimingSTA/DESIGN.md", "PEX/DESIGN.md", "LayoutCommand/DESIGN.md", "ElectricalStandardLayout/DESIGN.md", "PhysicalStageImport/DESIGN.md", "ProfileExecution/DESIGN.md"]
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
