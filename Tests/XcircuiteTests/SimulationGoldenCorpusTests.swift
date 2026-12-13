import Foundation
import CircuiteFoundation
import CircuiteFoundationFileSystem
import Testing
import Xcircuite
import XcircuiteFlowCLISupport
import DesignFlowKernel

@Suite("Simulation golden corpus", .timeLimit(.minutes(1)))
struct SimulationGoldenCorpusTests {
    @Test func runnerExecutesCheckedInGoldenCorpusAndPersistsCaseArtifacts() async throws {
        let packageRoot = try materializeGoldenCorpusProject()
        let artifactDirectory = try makeTemporaryRoot("simulation-golden-corpus-runner")
        defer {
            removeTemporaryRoot(packageRoot)
            removeTemporaryRoot(artifactDirectory)
        }
        let suite = try SimulationGoldenCorpusSuiteSpec.load(from: suiteURL(packageRoot: packageRoot))

        let report = try await SimulationGoldenCorpusRunner().run(
            suite: suite,
            projectRoot: packageRoot,
            artifactDirectory: artifactDirectory
        )

        #expect(report.schemaVersion == 2)

        #expect(report.status == "passed")
        #expect(report.summary.caseCount == 5)
        #expect(report.summary.passedCaseCount == 5)
        #expect(report.coverageTags.contains("simulation.analysis.dc"))
        #expect(report.coverageTags.contains("simulation.analysis.ac"))
        #expect(report.coverageTags.contains("simulation.analysis.tran"))
        #expect(report.coverageTags.contains("simulation.diagnostic.parser"))
        #expect(report.coverageTags.contains("simulation.diagnostic.model"))
        #expect(report.coverageTags.contains("simulation.failure.expected"))
        #expect(report.coverageTags.contains("simulation.waveform.branch-current"))
        #expect(report.coverageTags.contains("simulation.waveform.complex-frequency"))
        #expect(report.coverageTags.contains("simulation.waveform.semantic-node"))
        #expect(report.coverageTags.contains("simulation.waveform.time-domain"))

        let caseByID = Dictionary(uniqueKeysWithValues: report.cases.map { ($0.caseID, $0) })
        let dcCase = try #require(caseByID["dc-resistor-sweep"])
        let acCase = try #require(caseByID["ac-rc-low-pass"])
        let transientCase = try #require(caseByID["tran-rc-step"])
        let parserFailureCase = try #require(caseByID["parser-undefined-parameter"])
        let modelFailureCase = try #require(caseByID["model-missing-subcircuit"])

        #expect(dcCase.analysisLabel == "dc")
        #expect(acCase.analysisLabel == "ac")
        #expect(transientCase.analysisLabel == "tran")
        #expect(parserFailureCase.observedGateStatus == "failed")
        #expect(parserFailureCase.diagnostics.contains { $0.hasPrefix("Undefined parameter (symbol ") })
        #expect(!modelFailureCase.diagnostics.contains { $0.contains("Undefined parameter") })
        #expect(modelFailureCase.observedGateStatus == "failed")
        #expect(modelFailureCase.diagnostics.contains { $0.contains("Undefined subcircuit") })
        #expect(dcCase.comparison?.comparedVariables.map(\.variableName) == ["V(in)", "I(v1)"])
        #expect(acCase.comparison?.comparedVariables.map(\.variableName) == [
            "V(in)_real",
            "V(in)_imag",
            "V(out)_real",
            "V(out)_imag",
            "I(v1)_real",
            "I(v1)_imag",
        ])
        #expect(transientCase.comparison?.comparedVariables.map(\.variableName) == ["V(in)", "V(out)", "I(v1)"])

        for caseResult in report.cases {
            #expect(caseResult.status == "passed")
            if caseResult.expectedGateStatus == "passed" {
                #expect(caseResult.observedGateStatus == "passed")
                #expect(caseResult.comparison?.gateStatus == "passed")
                let waveformArtifact = try #require(caseResult.candidateWaveformArtifact)
                let comparisonArtifact = try #require(caseResult.comparisonArtifact)
                #expect(waveformArtifact.digest.hexadecimalValue.count == 64)
                #expect(comparisonArtifact.digest.hexadecimalValue.count == 64)
                #expect(waveformArtifact.byteCount > 0)
                #expect(comparisonArtifact.byteCount > 0)
                let waveformPath = try waveformArtifact.requireLocalRelativePath().stringValue
                let comparisonPath = try comparisonArtifact.requireLocalRelativePath().stringValue
                #expect(FileManager.default.fileExists(
                    atPath: artifactDirectory.appending(path: waveformPath).path(percentEncoded: false)
                ))
                #expect(FileManager.default.fileExists(
                    atPath: artifactDirectory.appending(path: comparisonPath).path(percentEncoded: false)
                ))
                #expect(LocalArtifactVerifier().verify(
                    waveformArtifact.reference,
                    at: try waveformArtifact.localLocator(),
                    relativeTo: artifactDirectory
                ).isVerified)
                #expect(LocalArtifactVerifier().verify(
                    comparisonArtifact.reference,
                    at: try comparisonArtifact.localLocator(),
                    relativeTo: artifactDirectory
                ).isVerified)
            } else {
                #expect(caseResult.observedGateStatus == "failed")
                #expect(caseResult.candidateWaveformArtifact == nil)
                #expect(caseResult.comparisonArtifact == nil)
                #expect(!caseResult.diagnostics.isEmpty)
            }
        }
    }

    @Test func runnerRejectsUnsafeCaseIDBeforeArtifactWrite() async throws {
        let projectRoot = try makeTemporaryRoot("simulation-golden-unsafe-case")
        let artifactRoot = try makeTemporaryRoot("simulation-golden-unsafe-case-artifacts")
        defer {
            removeTemporaryRoot(projectRoot)
            removeTemporaryRoot(artifactRoot)
        }
        try writeMinimalCorpusInputs(projectRoot: projectRoot)
        let suite = SimulationGoldenCorpusSuiteSpec(
            suiteID: "unsafe-case-suite",
            cases: [
                SimulationGoldenCorpusCaseSpec(
                    caseID: "../escape",
                    netlistPath: "fixtures/input.cir",
                    goldenWaveformPath: "fixtures/golden.csv",
                    expectedGateStatus: "passed"
                ),
            ]
        )

        await #expect(throws: SimulationGoldenCorpusRunnerError.invalidIdentifier(
            kind: "caseID",
            value: "../escape"
        )) {
            _ = try await SimulationGoldenCorpusRunner().run(
                suite: suite,
                projectRoot: projectRoot,
                artifactDirectory: artifactRoot
            )
        }
        let escapedPath = artifactRoot
            .deletingLastPathComponent()
            .appending(path: "escape")
            .path(percentEncoded: false)
        #expect(!FileManager.default.fileExists(atPath: escapedPath))
    }

    @Test func runnerRejectsAbsoluteCorpusPathBeforeExpectedFailureEvaluation() async throws {
        let projectRoot = try makeTemporaryRoot("simulation-golden-absolute-path")
        let artifactRoot = try makeTemporaryRoot("simulation-golden-absolute-path-artifacts")
        defer {
            removeTemporaryRoot(projectRoot)
            removeTemporaryRoot(artifactRoot)
        }
        try writeMinimalCorpusInputs(projectRoot: projectRoot)
        let absoluteNetlistPath = projectRoot
            .appending(path: "fixtures")
            .appending(path: "input.cir")
            .path(percentEncoded: false)
        let suite = SimulationGoldenCorpusSuiteSpec(
            suiteID: "absolute-path-suite",
            cases: [
                SimulationGoldenCorpusCaseSpec(
                    caseID: "absolute-path-case",
                    netlistPath: absoluteNetlistPath,
                    goldenWaveformPath: "fixtures/golden.csv",
                    expectedGateStatus: "failed",
                    expectedDiagnosticSubstrings: ["project-relative"]
                ),
            ]
        )

        await #expect(throws: SimulationGoldenCorpusRunnerError.invalidProjectRelativePath(
            absoluteNetlistPath
        )) {
            _ = try await SimulationGoldenCorpusRunner().run(
                suite: suite,
                projectRoot: projectRoot,
                artifactDirectory: artifactRoot
            )
        }
    }

    @Test func runnerRejectsDottedCorpusPathBeforeExecution() async throws {
        let projectRoot = try makeTemporaryRoot("simulation-golden-dotted-path")
        let artifactRoot = try makeTemporaryRoot("simulation-golden-dotted-path-artifacts")
        defer {
            removeTemporaryRoot(projectRoot)
            removeTemporaryRoot(artifactRoot)
        }
        try writeMinimalCorpusInputs(projectRoot: projectRoot)
        let dottedNetlistPath = "fixtures/./input.cir"
        let suite = SimulationGoldenCorpusSuiteSpec(
            suiteID: "dotted-path-suite",
            cases: [
                SimulationGoldenCorpusCaseSpec(
                    caseID: "dotted-path-case",
                    netlistPath: dottedNetlistPath,
                    goldenWaveformPath: "fixtures/golden.csv",
                    expectedGateStatus: "failed",
                    expectedDiagnosticSubstrings: ["project-relative"]
                ),
            ]
        )

        await #expect(throws: SimulationGoldenCorpusRunnerError.pathEscapesProjectRoot(
            dottedNetlistPath
        )) {
            _ = try await SimulationGoldenCorpusRunner().run(
                suite: suite,
                projectRoot: projectRoot,
                artifactDirectory: artifactRoot
            )
        }
    }

    @Test func runnerRejectsExpectedFailureWithoutDiagnosticContract() async throws {
        let projectRoot = try makeTemporaryRoot("simulation-golden-vacuous-expected-failure")
        defer { removeTemporaryRoot(projectRoot) }
        try writeMinimalCorpusInputs(projectRoot: projectRoot)
        let suite = SimulationGoldenCorpusSuiteSpec(
            suiteID: "vacuous-expected-failure-suite",
            cases: [
                SimulationGoldenCorpusCaseSpec(
                    caseID: "vacuous-expected-failure",
                    netlistPath: "fixtures/input.cir",
                    goldenWaveformPath: "fixtures/golden.csv",
                    expectedGateStatus: "failed"
                ),
            ]
        )

        await #expect(throws: SimulationGoldenCorpusRunnerError.expectedFailureRequiresDiagnostics(
            caseID: "vacuous-expected-failure"
        )) {
            _ = try await SimulationGoldenCorpusRunner().run(
                suite: suite,
                projectRoot: projectRoot
            )
        }
    }

    @Test func runnerDoesNotAcceptMissingGoldenFileAsExpectedFailure() async throws {
        let projectRoot = try makeTemporaryRoot("simulation-golden-missing-golden")
        defer { removeTemporaryRoot(projectRoot) }
        try writeText(
            """
            * minimal simulation golden corpus fixture
            V1 in 0 0
            R1 in 0 1k
            .dc V1 0 1 1
            .end
            """,
            toProjectPath: "fixtures/input.cir",
            projectRoot: projectRoot
        )
        let suite = SimulationGoldenCorpusSuiteSpec(
            suiteID: "missing-golden-suite",
            cases: [
                SimulationGoldenCorpusCaseSpec(
                    caseID: "missing-golden",
                    netlistPath: "fixtures/input.cir",
                    goldenWaveformPath: "fixtures/missing-golden.csv",
                    expectedGateStatus: "failed",
                    expectedDiagnosticSubstrings: [
                        "Simulation golden corpus infrastructure error",
                    ]
                ),
            ]
        )

        let report = try await SimulationGoldenCorpusRunner().run(
            suite: suite,
            projectRoot: projectRoot
        )
        let caseResult = try #require(report.cases.first)

        #expect(report.status == "failed")
        #expect(report.summary.failedCaseCount == 1)
        #expect(caseResult.status == "failed")
        #expect(caseResult.observedGateStatus == "failed")
        #expect(caseResult.comparison == nil)
        #expect(caseResult.candidateWaveformArtifact == nil)
        #expect(caseResult.comparisonArtifact == nil)
        #expect(caseResult.diagnostics.contains {
            $0.contains("Simulation golden corpus infrastructure error prevented expected-failure acceptance")
        })
    }

    @Test func cliAssessesCheckedInGoldenCorpusAndWritesReport() async throws {
        let packageRoot = try materializeGoldenCorpusProject()
        let outputRoot = try makeTemporaryRoot("simulation-golden-corpus-cli-report")
        defer {
            removeTemporaryRoot(packageRoot)
            removeTemporaryRoot(outputRoot)
        }
        let outputURL = outputRoot.appending(path: "simulation-golden-corpus-report.json")

        let output = try await XcircuiteFlowCLICommand.run(arguments: [
            "assess-simulation-golden-corpus",
            "--project-root", packageRoot.path(percentEncoded: false),
            "--suite", suiteURL(packageRoot: packageRoot).path(percentEncoded: false),
            "--out", outputURL.path(percentEncoded: false),
            "--pretty",
        ])
        let stdoutReport = try JSONDecoder().decode(
            SimulationGoldenCorpusReport.self,
            from: Data(output.utf8)
        )
        let persistedReport = try JSONDecoder().decode(
            SimulationGoldenCorpusReport.self,
            from: Data(contentsOf: outputURL)
        )
        let artifactRoot = packageRoot
            .appending(path: ".xcircuite")
            .appending(path: "assessments")
            .appending(path: "simulation-golden")
            .appending(path: stdoutReport.suiteID)

        #expect(stdoutReport == persistedReport)
        #expect(stdoutReport.status == "passed")
        #expect(stdoutReport.summary.caseCount == 5)
        #expect(stdoutReport.coverageTags.contains("simulation.analysis.ac"))
        #expect(stdoutReport.coverageTags.contains("simulation.analysis.tran"))
        #expect(stdoutReport.coverageTags.contains("simulation.failure.expected"))
        #expect(stdoutReport.coverageTags.contains("simulation.waveform.semantic-node"))
        #expect(stdoutReport.cases.allSatisfy { $0.status == "passed" })
        for result in stdoutReport.cases where result.expectedGateStatus == "passed" {
            #expect(result.comparison?.gateStatus == "passed")
            let waveform = try #require(result.candidateWaveformArtifact)
            let relativePath = try waveform.requireLocalRelativePath()
            #expect(relativePath.stringValue == "\(result.caseID)/candidate-waveform.csv")
            let locator = try waveform.localLocator()
            let verification = LocalArtifactVerifier().verify(waveform.reference, at: locator, relativeTo: artifactRoot)
            #expect(verification.isVerified)
        }
        #expect(stdoutReport.cases.filter { $0.expectedGateStatus == "failed" }.allSatisfy {
            $0.observedGateStatus == "failed" && !$0.diagnostics.isEmpty
        })
    }

    @Test func actionDomainSnapshotIncludesGoldenCorpusAssessmentOperation() async throws {
        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "simulation-golden-corpus-action-domain",
            generatedAt: "2026-06-29T00:00:00Z"
        )
        let simulation = try #require(snapshot.domains.first { $0.domainID == "simulation-analysis" })
        let operation = try #require(simulation.operations.first {
            $0.operationID == "simulation.assess-golden-corpus"
        })

        #expect(operation.readinessState == .declared)
        #expect(operation.maturity == .planned)
        #expect(operation.registrationKind == nil)
        #expect(!operation.candidateMutationExecutable)
        #expect(operation.inputRefs.contains("simulation-golden-corpus-suite-ref"))
        #expect(operation.producedArtifacts.contains("simulation-golden-corpus-report"))
        #expect(operation.verificationGates.contains("simulation-metric-gate"))
    }

    private func suiteURL(packageRoot: URL) -> URL {
        packageRoot
            .appending(path: "Tests")
            .appending(path: "XcircuiteTests")
            .appending(path: "Fixtures")
            .appending(path: "SimulationGoldenCorpus")
            .appending(path: "simulation-golden-suite.json")
    }

    private func materializeGoldenCorpusProject() throws -> URL {
        let root = try makeTemporaryRoot("simulation-golden-corpus-project")
        try materializeGoldenCorpusResources(in: root)
        return root
    }

    private func materializeGoldenCorpusResources(in root: URL) throws {
        let resourceRoot = try #require(Bundle.module.url(
            forResource: "SimulationGoldenCorpus",
            withExtension: nil,
            subdirectory: "Fixtures"
        ))
        let destination = root
            .appending(path: "Tests/XcircuiteTests/Fixtures/SimulationGoldenCorpus")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        for fileName in Self.goldenCorpusResourceNames {
            let data = try Data(contentsOf: resourceRoot.appending(path: fileName))
            try data.write(to: destination.appending(path: fileName), options: .atomic)
        }
    }

    private static let goldenCorpusResourceNames = [
        "ac-rc-low-pass-golden.csv",
        "ac-rc-low-pass.cir",
        "dc-resistor-golden.csv",
        "dc-resistor.cir",
        "failure-dummy-golden.csv",
        "model-missing-subcircuit.cir",
        "parser-undefined-parameter.cir",
        "simulation-golden-suite.json",
        "tran-rc-step-golden.csv",
        "tran-rc-step.cir",
    ]

    private func writeText(
        _ text: String,
        toProjectPath path: String,
        projectRoot: URL
    ) throws {
        let url = projectRoot.appending(path: path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func writeMinimalCorpusInputs(projectRoot: URL) throws {
        try writeText(
            """
            * minimal simulation golden corpus fixture
            V1 in 0 0
            R1 in 0 1k
            .dc V1 0 1 1
            .end
            """,
            toProjectPath: "fixtures/input.cir",
            projectRoot: projectRoot
        )
        try writeText(
            """
            v1,V(in),I(v1)
            0.0,0.0,0.0
            1.0,1.0000000000000004,-0.0010000000020000005
            """,
            toProjectPath: "fixtures/golden.csv",
            projectRoot: projectRoot
        )
    }

    private func makeTemporaryRoot(_ name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "xcircuite-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func removeTemporaryRoot(_ root: URL) {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove temporary root: \(error)")
        }
    }
}
