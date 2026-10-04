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
        releasedDependency(
            named: "DesignDatabase",
            exactVersion: "26.812.1"
        ),
        releasedDependency(named: "LogicDesignDatabaseIntegration", exactVersion: "26.812.0"),
        .package(url: "https://github.com/1amageek/PDKDesignDatabaseIntegration.git", revision: "41ee7caf8ab1ed70339f200bf7f28e1c78ebfece"),
        .package(url: "https://github.com/1amageek/StandardCellLibraryDesignDatabaseIntegration.git", revision: "a914ef40131daa73a29d2951265cbda168276474"),
        .package(url: "https://github.com/1amageek/CircuitDesignDatabaseIntegration.git", revision: "37fa4a754fe5f736958368461ae3fc4915535326"),
        .package(url: "https://github.com/1amageek/LayoutDesignDatabaseIntegration.git", revision: "8420076474598b8354ca67068abd8a5565e63b31"),
        .package(url: "https://github.com/1amageek/PhysicalDesignDatabaseIntegration.git", revision: "004f5e930c52cdd6988b9d927b1e39263259fd26"),
        .package(url: "https://github.com/1amageek/ParasiticDesignDatabaseIntegration.git", revision: "d0571d10397ee766a406f89a671eb05fc5556ffc"),
        .package(url: "https://github.com/1amageek/TimingDesignDatabaseIntegration.git", revision: "e7e4c8ed32031e762807402389a4d02adc5358d1"),
        .package(url: "https://github.com/1amageek/DFTDesignDatabaseIntegration.git", revision: "7bda86d4f3cb6967cd61edb0fa5fc0c9d8f836df"),
        .package(url: "https://github.com/1amageek/EDAInteroperability.git", revision: "e8c709203a8c8cd754f84b293217b8f4c3cc41ca"),
        releasedDependency(
            named: "ToolQualification",
            exactVersion: "26.812.0"
        ),
        releasedDependency(
            named: "DesignFlowKernel",
            exactVersion: "26.812.0"
        ),
        .package(url: "https://github.com/1amageek/DRCEngine.git", revision: "0d4aeeaacff159560d81e1386d67aad22177fc7d"),
        .package(url: "https://github.com/1amageek/LVSEngine.git", revision: "71866eeb5a13b03f92c9c1654e5d90583488d8aa"),
        .package(url: "https://github.com/1amageek/PEXEngine.git", revision: "fe1895d30958127d6c59ee5d55567159f4cd40c6"),
        .package(url: "https://github.com/1amageek/CoreSpice.git", revision: "8fbcee58575b37a01795e11110731cfc16566520"),
        .package(url: "https://github.com/1amageek/swift-mask-data.git", revision: "d62cc0d52bbe9fa66957d5e2a954765cc885cd4d"),
        .package(url: "https://github.com/1amageek/semiconductor-layout.git", revision: "688ffac1839a0705e907e8a5ed665f32e591b057"),
        releasedDependency(
            named: "SignoffToolSupport",
            exactVersion: "26.812.0"
        ),
        .package(url: "https://github.com/1amageek/PDKKit.git", revision: "397056f97812a1b7da7e79993b3e0d1fa6cb6476"),
        releasedDependency(
            named: "LogicDesign",
            exactVersion: "26.812.0"
        ),
        .package(url: "https://github.com/1amageek/TimingEngine.git", revision: "9dad85f41c7f8e3ad596ef80ac2904cf20d6852d"),
        .package(url: "https://github.com/1amageek/LogicEngine.git", revision: "674db325d2d140b2bc942a1062bcc304c6a85bf5"),
        .package(url: "https://github.com/1amageek/RTLVerificationEngine.git", revision: "9969df1c6856c863962eb80c2dea6d50960409b5"),
        .package(url: "https://github.com/1amageek/DFTEngine.git", revision: "0bc5eba2486f31b150d6ec64c106bf558cdac347"),
        .package(url: "https://github.com/1amageek/PhysicalDesignEngine.git", revision: "f7d3b6b8d9bf8c54e151f14049ed512deb80ac12"),
        .package(url: "https://github.com/1amageek/ElectricalSignoffEngine.git", revision: "2f4affeddbc1af7ae05fd2a19b957554edbe0922"),
        .package(url: "https://github.com/1amageek/ReleaseEngine.git", revision: "d63588704e835a13210d66df96cb45591891ae68"),
        databaseFrameworkDependency,
    ],
    targets: [
        .target(
            name: "XcircuiteDatabaseProviders",
            dependencies: [
                .product(name: "DesignDatabaseCore", package: "DesignDatabase"),
                .product(name: "DesignDatabaseRuntime", package: "DesignDatabase"),
                .product(name: "Database", package: "database-framework"),
            ]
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
                .product(name: "LEF", package: "swift-mask-data"),
                .product(name: "LayoutCommands", package: "semiconductor-layout"),
                .product(name: "SignoffToolSupport", package: "SignoffToolSupport"),
                .product(name: "PDKKit", package: "PDKKit"),
                .product(name: "PDKCore", package: "PDKKit"),
                .product(name: "PDKDiscovery", package: "PDKKit"),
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
            exclude: ["DESIGN.md", "TimingSTA/DESIGN.md", "PEX/DESIGN.md", "LayoutCommand/DESIGN.md", "ElectricalStandardLayout/DESIGN.md"]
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
            ]
        ),
        .executableTarget(
            name: "XcircuiteFlowCLI",
            dependencies: ["XcircuiteFlowCLISupport"]
        ),
        .testTarget(
            name: "XcircuiteTests",
            dependencies: [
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
