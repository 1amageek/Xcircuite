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
        .package(url: "https://github.com/1amageek/DesignDatabase.git", revision: "78f1c2e28e804e7c750014827e9f18c88c2272e3"),
        .package(url: "https://github.com/1amageek/LogicDesignDatabaseIntegration.git", revision: "3a90516c438c497dc5be1d3665fde6fea7e9f07d"),
        .package(url: "https://github.com/1amageek/PDKDesignDatabaseIntegration.git", revision: "d0bb32057bd5a084ddea461d9bc75a552a18163b"),
        .package(url: "https://github.com/1amageek/StandardCellLibraryDesignDatabaseIntegration.git", revision: "ef4f398bf30256bc3fd8680e78f499cf67810dd1"),
        .package(url: "https://github.com/1amageek/CircuitDesignDatabaseIntegration.git", revision: "538fd031aaa91e2387bc4d2ebec3888fa893988c"),
        .package(url: "https://github.com/1amageek/LayoutDesignDatabaseIntegration.git", revision: "c68bd864b097afbd48f8cd607fbf4f5f35c3867f"),
        .package(url: "https://github.com/1amageek/PhysicalDesignDatabaseIntegration.git", revision: "1d8d30a1df10b852a3d49b7897f4dca134892faa"),
        .package(url: "https://github.com/1amageek/ParasiticDesignDatabaseIntegration.git", revision: "fc27f9aed1a057b256d96d23aec16536cbfe7392"),
        .package(url: "https://github.com/1amageek/TimingDesignDatabaseIntegration.git", revision: "ff4d81dfdd9009cd539618855b27983e249bb715"),
        .package(url: "https://github.com/1amageek/DFTDesignDatabaseIntegration.git", revision: "4a99cb177c1be1c2e79ec9492e92292367f29d2b"),
        .package(url: "https://github.com/1amageek/EDAInteroperability.git", revision: "fb605f8c5072714a793155dea964bcced175fee9"),
        .package(url: "https://github.com/1amageek/ToolQualification.git", revision: "01742440a723dd7fc2a426242dc26d4b1c97ac5f"),
        .package(url: "https://github.com/1amageek/DesignFlowKernel.git", revision: "8a1ea1883454e4c3ea8c5f59ebca57db0a1f8369"),
        .package(url: "https://github.com/1amageek/DRCEngine.git", revision: "6f70e080e96ed53ca44e77d9c30b49465fe9598c"),
        .package(url: "https://github.com/1amageek/LVSEngine.git", revision: "db9449426d3d2ba2ac48a2f5de75fca25a542eb9"),
        .package(url: "https://github.com/1amageek/PEXEngine.git", revision: "9ddde373a60aad753aa3d6268cf4988cb8b0bb73"),
        .package(url: "https://github.com/1amageek/CoreSpice.git", revision: "305d0933018f8a987c73c5186f53740ca315a516"),
        .package(url: "https://github.com/1amageek/swift-mask-data.git", revision: "41f72fe3ca7a35b1cda53f59e780b029faf1b718"),
        .package(url: "https://github.com/1amageek/semiconductor-layout.git", revision: "8b9645c0f6fa7bcb8558a883443bac73894ed4eb"),
        releasedDependency(
            named: "SignoffToolSupport",
            exactVersion: "26.812.0"
        ),
        .package(url: "https://github.com/1amageek/PDKKit.git", revision: "04a0be1c6e977ee67346680081cf4967b84f8fb7"),
        releasedDependency(
            named: "LogicDesign",
            exactVersion: "26.812.0"
        ),
        .package(url: "https://github.com/1amageek/TimingEngine.git", revision: "c2ab78d2d218a4af5dc2d162ec1ec395371051cb"),
        .package(url: "https://github.com/1amageek/LogicEngine.git", revision: "d342b86b1f31ef81d6a30bd4e3221eccd68b2121"),
        .package(url: "https://github.com/1amageek/RTLVerificationEngine.git", revision: "91298d8c75d1330b98b0bfc955f1d51be31e5206"),
        .package(url: "https://github.com/1amageek/DFTEngine.git", revision: "14d006f4a781b6fd78007d59f476d2df1bf28d8a"),
        .package(url: "https://github.com/1amageek/PhysicalDesignEngine.git", revision: "ed1640da60c8bc9179477de35787a24fca3e75f7"),
        .package(url: "https://github.com/1amageek/ElectricalSignoffEngine.git", revision: "b0a5a325346e1a4e2b0a9b21c10997de752d65a2"),
        .package(url: "https://github.com/1amageek/ReleaseEngine.git", revision: "3ec4c27c439d4fe8318c28d9f2b33bb28db07e8d"),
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
