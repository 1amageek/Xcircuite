import Foundation
import CircuiteFoundation
import PEXEngine

struct FixturePEXExtractor: PEXExtracting {
    let timingInverter: Bool
    let backendID = "test-fixture"
    let capabilities = PEXBackendCapabilities(
        supportsCouplingCaps: true,
        supportsCornerSweep: true,
        supportsIncremental: false,
        supportsRCReduction: false,
        nativeOutputFormats: [.spef]
    )

    func prepare(_ context: PEXExecutionContext) async throws {
        try FileManager.default.createDirectory(
            at: context.rawOutputDirectory,
            withIntermediateDirectories: true
        )
    }

    func execute(_ context: PEXExecutionContext) async throws -> PEXAdapterExecutionResult {
        let temperatureScale = 1 + ((context.corner.temperature ?? 25) - 25) * 0.003
        let capacitance = 0.05 * temperatureScale
        let resistance = 10 * temperatureScale
        let header = """
        *SPEF "IEEE 1481-1998"
        *DESIGN "\(context.topCell)"
        *DATE "2026-01-01"
        *VENDOR "XcircuiteTests"
        *PROGRAM "FixturePEXExtractor"
        *VERSION "1.0"
        *DESIGN_FLOW "EXTERNAL"
        *DIVIDER /
        *DELIMITER :
        *BUS_DELIMITER [ ]
        *T_UNIT 1 NS
        *C_UNIT 1 PF
        *R_UNIT 1 OHM
        *L_UNIT 1 HENRY

        """
        let signals = """
        *PORTS
        in I
        out O

        *D_NET in \(capacitance)
        *CONN
        *P in I
        *I U1:A I
        *CAP
        1 U1:A \(capacitance)
        *RES
        1 in U1:A \(resistance)
        *END

        *D_NET out \(capacitance * 2)
        *CONN
        *I U1:Y O
        *P out O
        *CAP
        1 out \(capacitance * 2)
        *RES
        1 U1:Y out \(resistance * 2)
        *END
        """
        let supply = """
        *NAME_MAP
        *1 VDD
        *2 VSS

        *PORTS
        VDD I
        VSS O

        *D_NET VDD \(capacitance)
        *CONN
        *I \(context.topCell):VDD I
        *CAP
        1 VDD:1 \(capacitance)
        *RES
        1 VDD:1 VDD:2 \(resistance)
        *END

        *D_NET VSS \(capacitance * 2)
        *CONN
        *I \(context.topCell):VSS O
        *CAP
        1 VSS:1 \(capacitance * 2)
        *RES
        1 VSS:1 VSS:2 \(resistance * 2)
        *END
        """
        let spef = header + "\n" + (timingInverter ? signals : supply)
        let outputURL = context.rawOutputDirectory.appending(path: "\(context.corner.id.value).spef")
        try Data(spef.utf8).write(to: outputURL, options: .atomic)
        let executionIdentity = try fixturePEXExecutionIdentity()
        return try PEXAdapterExecutionResult(
            output: .raw(PEXRawOutput(
                format: .spef,
                fileURLs: [outputURL],
                metadata: ["generator": backendID]
            )),
            generatedArtifacts: [
                PEXGeneratedArtifact(
                    kind: .rawOutput,
                    stage: .backendExecution,
                    cornerID: context.corner.id,
                    url: outputURL,
                    producer: executionIdentity.producer
                ),
            ],
            executionIdentity: executionIdentity
        )
    }

    func cleanup(_ context: PEXExecutionContext) async {}
}

func fixturePEXExecutionIdentity() throws -> PEXBackendExecutionIdentity {
    let digest = try ContentDigest(
        algorithm: .sha256,
        hexadecimalValue: String(repeating: "1", count: 64)
    )
    let producer = try ProducerIdentity(
        kind: .tool,
        identifier: "pex-test-fixture",
        version: "unqualified",
        build: digest.hexadecimalValue
    )
    return try PEXBackendExecutionIdentity(
        producer: producer,
        binaryDigest: digest,
        invocation: ExecutionInvocation.inProcess(entryPoint: "XcircuiteTests.FixturePEXExtractor"),
        environment: ExecutionEnvironmentFingerprint(
            platform: "test",
            architecture: "test",
            toolchain: "test"
        )
    )
}

func makeFixturePEXEngine(timingInverter: Bool = false) -> DefaultPEXEngine {
    DefaultPEXEngine(
        adapterRegistry: PEXAdapterRegistry(adapters: [FixturePEXExtractor(timingInverter: timingInverter)]),
        parserRegistry: PEXDefaultParsers.makeRegistry()
    )
}
