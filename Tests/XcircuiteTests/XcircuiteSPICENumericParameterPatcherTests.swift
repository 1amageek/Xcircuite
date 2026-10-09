import Foundation
import CoreSpiceIO
import Testing
import Xcircuite

@Suite("Xcircuite SPICE numeric parameter patcher")
struct XcircuiteSPICENumericParameterPatcherTests {
    @Test func patchesOnlyTheDeclaredExactComponentParameter() async throws {
        let source = Data(
            """
            Exact parameter patch
            V1 in 0 dc 1
            R1 in out 1k
            R2 out 0 2k
            .op
            .end
            """.utf8
        )

        let result = try await XcircuiteSPICENumericParameterPatcher().patch(
            source: source,
            assignments: [
                XcircuiteParameterAssignment(
                    name: "resistance",
                    value: 1_250,
                    unit: "ohm",
                    target: XcircuiteCircuitParameterTarget(
                        instanceName: "R1",
                        parameterName: "R"
                    )
                ),
            ],
            fileName: "exact-parameter-patch.cir"
        )

        #expect(result.content != source)
        let parsed = try await SPICEIO.parse(
            String(decoding: result.content, as: UTF8.self),
            fileName: "patched-exact-parameter.cir"
        ).get()
        let resistor = try #require(
            parsed.components.first { $0.name == "r1" }
        )
        #expect(resistor.parameters["r"] == .numeric(1_250))
        #expect(result.edits == [XcircuiteNetlistParameterEdit(
            assignmentName: "resistance",
            targetKind: "component-parameter",
            targetName: "r1",
            parameterName: "r",
            value: 1_250,
            unit: "ohm"
        )])
    }

    @Test func rejectsAssignmentWithoutExactTarget() async {
        let assignment = XcircuiteParameterAssignment(
            name: "resistance",
            value: 1_250,
            unit: "ohm"
        )

        await #expect(
            throws: XcircuiteSPICENumericParameterPatchError
                .missingExactTarget(assignmentName: "resistance")
        ) {
            _ = try await XcircuiteSPICENumericParameterPatcher().patch(
                source: Self.validSource,
                assignments: [assignment],
                fileName: nil
            )
        }
    }

    @Test(arguments: [
        "",
        ".model cm c(cj=1p)",
        ".param cm=3p\n.model cm c(cj=1p)",
        ".subckt child a\n.model cm c(cj=2p)\n.ends child",
    ])
    func preservesBareCapacitorRoleWhenPatchingInitialCondition(
        declarations: String
    ) async throws {
        let source = Data(
            """
            Preserve capacitor source role
            C1 a 0 cm ic=0
            \(declarations)
            .end
            """.utf8
        )
        let result = try await XcircuiteSPICENumericParameterPatcher().patch(
            source: source,
            assignments: [XcircuiteParameterAssignment(
                name: "initial-condition",
                value: 0.25,
                target: XcircuiteCircuitParameterTarget(
                    instanceName: "C1",
                    parameterName: "IC"
                )
            )]
        )
        let serialized = String(decoding: result.content, as: UTF8.self)
        #expect(serialized.contains("c1 a 0 cm ic="))
        let parsed = try await SPICEIO.parse(serialized).get()
        let capacitor = try #require(parsed.components.first { $0.name == "c1" })
        #expect(capacitor.passiveModelCandidate == "cm")
        #expect(capacitor.modelName == nil)
        #expect(capacitor.parameters["c"] == .expression(.identifier("cm")))
        #expect(capacitor.parameters["ic"] == .numeric(0.25))
    }

    @Test func preservesBareResistorRoleWhenPatchingTemperature() async throws {
        let result = try await XcircuiteSPICENumericParameterPatcher().patch(
            source: Data("Preserve resistor source role\nR1 a 0 rm temp=27\n.end".utf8),
            assignments: [XcircuiteParameterAssignment(
                name: "temperature",
                value: 50,
                target: XcircuiteCircuitParameterTarget(
                    instanceName: "R1",
                    parameterName: "TEMP"
                )
            )]
        )
        let serialized = String(decoding: result.content, as: UTF8.self)
        #expect(serialized.contains("r1 a 0 rm temp="))
        let parsed = try await SPICEIO.parse(serialized).get()
        let resistor = try #require(parsed.components.first { $0.name == "r1" })
        #expect(resistor.passiveModelCandidate == "rm")
        #expect(resistor.modelName == nil)
        #expect(resistor.parameters["r"] == .expression(.identifier("rm")))
        #expect(resistor.parameters["temp"] == .numeric(50))
    }

    @Test(arguments: [
        ("C1 a 0 cm ic=0", "c1", "c"),
        ("R1 a 0 rm temp=27", "r1", "r"),
    ])
    func rejectsAmbiguousPassivePrimaryValue(
        component: String,
        instance: String,
        parameter: String
    ) async {
        await #expect(
            throws: XcircuiteSPICENumericParameterPatchError.ambiguousPassivePrimaryValue(
                instance: instance,
                parameter: parameter
            )
        ) {
            _ = try await XcircuiteSPICENumericParameterPatcher().patch(
                source: Data("Ambiguous passive primary value\n\(component)\n.end".utf8),
                assignments: [XcircuiteParameterAssignment(
                    name: "primary-value",
                    value: 2,
                    target: XcircuiteCircuitParameterTarget(
                        instanceName: instance,
                        parameterName: parameter
                    )
                )]
            )
        }
    }

    @Test(arguments: [
        ("C1 a 0 c=1p", "c1", "c", false),
        ("C1 a 0 cm c=1p", "c1", "c", true),
        ("R1 a 0 rm r=1k", "r1", "r", true),
    ])
    func patchesExplicitPassivePrimaryValue(
        component: String,
        instance: String,
        parameter: String,
        hasModel: Bool
    ) async throws {
        let result = try await XcircuiteSPICENumericParameterPatcher().patch(
            source: Data("Explicit passive primary value\n\(component)\n.end".utf8),
            assignments: [XcircuiteParameterAssignment(
                name: "primary-value",
                value: 2,
                target: XcircuiteCircuitParameterTarget(
                    instanceName: instance,
                    parameterName: parameter
                )
            )]
        )
        let parsed = try await SPICEIO.parse(
            String(decoding: result.content, as: UTF8.self)
        ).get()
        let patched = try #require(parsed.components.first { $0.name == instance })
        #expect(patched.parameters[parameter] == .numeric(2))
        #expect(patched.passiveModelCandidate == nil)
        #expect(patched.modelName == (hasModel ? "\(parameter)m" : nil))
    }

    @Test func rejectsDuplicateExactTarget() async {
        await #expect(
            throws: XcircuiteSPICENumericParameterPatchError.duplicateTarget(
                instance: "r1",
                parameter: "r"
            )
        ) {
            _ = try await XcircuiteSPICENumericParameterPatcher().patch(
                source: Self.validSource,
                assignments: [
                    Self.assignment(value: 1_250),
                    XcircuiteParameterAssignment(
                        name: "resistance-duplicate",
                        value: 1_500,
                        unit: "ohm",
                        target: XcircuiteCircuitParameterTarget(
                            instanceName: "R1",
                            parameterName: "R"
                        )
                    ),
                ],
                fileName: nil
            )
        }
    }

    @Test func rejectsMissingInstanceAndParameter() async {
        let missingInstance = XcircuiteParameterAssignment(
            name: "missing-instance",
            value: 1_250,
            target: XcircuiteCircuitParameterTarget(
                instanceName: "r9",
                parameterName: "r"
            )
        )
        await #expect(
            throws: XcircuiteSPICENumericParameterPatchError.instanceNotFound("r9")
        ) {
            _ = try await XcircuiteSPICENumericParameterPatcher().patch(
                source: Self.validSource,
                assignments: [missingInstance],
                fileName: nil
            )
        }

        let missingParameter = XcircuiteParameterAssignment(
            name: "missing-parameter",
            value: 1_250,
            target: XcircuiteCircuitParameterTarget(
                instanceName: "r1",
                parameterName: "temperature"
            )
        )
        await #expect(
            throws: XcircuiteSPICENumericParameterPatchError.parameterNotFound(
                instance: "r1",
                parameter: "temperature"
            )
        ) {
            _ = try await XcircuiteSPICENumericParameterPatcher().patch(
                source: Self.validSource,
                assignments: [missingParameter],
                fileName: nil
            )
        }
    }

    @Test func rejectsNonFiniteValueBeforeParsingSource() async {
        await #expect(
            throws: XcircuiteSPICENumericParameterPatchError.nonFiniteValue(
                assignmentName: "resistance"
            )
        ) {
            _ = try await XcircuiteSPICENumericParameterPatcher().patch(
                source: Data([0xff]),
                assignments: [Self.assignment(value: .infinity)],
                fileName: nil
            )
        }
    }

    private static let validSource = Data(
        """
        Exact parameter patch
        V1 in 0 dc 1
        R1 in 0 1k
        .op
        .end
        """.utf8
    )

    private static func assignment(value: Double) -> XcircuiteParameterAssignment {
        XcircuiteParameterAssignment(
            name: "resistance",
            value: value,
            unit: "ohm",
            target: XcircuiteCircuitParameterTarget(
                instanceName: "r1",
                parameterName: "r"
            )
        )
    }
}
