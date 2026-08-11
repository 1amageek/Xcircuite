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
