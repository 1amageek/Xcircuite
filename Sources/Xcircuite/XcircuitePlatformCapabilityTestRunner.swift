import CircuiteFoundation
import CircuiteFoundationCrypto
import CircuiteFoundationFileSystem
import CircuiteFoundationFoundation
import DesignFlowKernel
import Foundation
import SignoffToolSupport

public struct XcircuitePlatformCapabilityTestRunner: Sendable {
    private let processRunner: any TimedProcessRunning
    private let cleanupTimeoutSeconds: Double

    public init(maximumOutputByteCount: UInt64 = 64 * 1_024 * 1_024, cleanupTimeoutSeconds: Double = 2) {
        self.processRunner = TimedProcessRunner(timeoutSeconds: 120,
            maximumOutputByteCount: maximumOutputByteCount, cleanupTimeoutSeconds: cleanupTimeoutSeconds)
        self.cleanupTimeoutSeconds = cleanupTimeoutSeconds
    }

    init(processRunner: any TimedProcessRunning, cleanupTimeoutSeconds: Double = 2) {
        self.processRunner = processRunner
        self.cleanupTimeoutSeconds = cleanupTimeoutSeconds
    }

    public func run(
        declaration: XcircuitePlatformCapabilityTestEvidence,
        evidenceRoot: URL
    ) async throws -> XcircuitePlatformCapabilityTestRun {
        do {
            try FlowIdentifierValidator().validate(declaration.evidenceID, kind: .artifactID)
        } catch {
            throw XcircuitePlatformCapabilityTestRunnerError.invalidEvidenceID(
                declaration.evidenceID
            )
        }
        try declaration.invocation.validate()
        guard declaration.resultArtifact == nil,
              declaration.retainedArtifacts.isEmpty,
              declaration.provenance == nil,
              declaration.exitStatus == nil else {
            throw XcircuitePlatformCapabilityTestRunnerError.declarationContainsExecutionResults
        }

        let canonicalRoot = evidenceRoot.standardizedFileURL.resolvingSymlinksInPath()
        let packageDirectory = canonicalRoot
            .appending(path: declaration.packagePath, directoryHint: .isDirectory)
            .standardizedFileURL
            .resolvingSymlinksInPath()
        guard packageDirectory.path == canonicalRoot.path
                || packageDirectory.path.hasPrefix(canonicalRoot.path + "/") else {
            throw XcircuitePlatformCapabilityTestRunnerError.packageDirectoryEscapesRoot(
                declaration.packagePath
            )
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(
            atPath: packageDirectory.path,
            isDirectory: &isDirectory
        ), isDirectory.boolValue else {
            throw XcircuitePlatformCapabilityTestRunnerError.packageDirectoryUnavailable(
                declaration.packagePath
            )
        }

        let xcodebuildURL = URL(filePath: declaration.invocation.xcodebuildPath)
            .standardizedFileURL
            .resolvingSymlinksInPath()
        let xcodebuildDigest = try measuredXcodebuildDigest(at: xcodebuildURL)
        let xcodebuildVersion = try await measuredXcodebuildVersion(at: xcodebuildURL)
        let xcodebuildIdentity = try ProducerIdentity(
            kind: .tool,
            identifier: xcodebuildURL.lastPathComponent,
            version: xcodebuildVersion,
            build: xcodebuildDigest.hexadecimalValue
        )
        let environment = try executionEnvironment(
            xcodebuildIdentity: xcodebuildIdentity,
            xcodebuildDigest: xcodebuildDigest
        )
        var executedDeclaration = declaration
        executedDeclaration.invocation.xcodebuildPath = xcodebuildURL.path
        try executedDeclaration.invocation.validate()

        let startedAt = try ExecutionTimestamp(Date())
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = Array(executedDeclaration.command.dropFirst())
        process.currentDirectoryURL = packageDirectory
        let result = try await runProcess(process)
        let completedAt = try ExecutionTimestamp(Date())
        guard try measuredXcodebuildDigest(at: xcodebuildURL) == xcodebuildDigest else {
            throw XcircuitePlatformCapabilityTestRunnerError
                .xcodebuildExecutableChangedDuringExecution(xcodebuildURL.path)
        }
        guard try await measuredXcodebuildVersion(at: xcodebuildURL) == xcodebuildVersion else {
            throw XcircuitePlatformCapabilityTestRunnerError
                .xcodebuildExecutableChangedDuringExecution(xcodebuildURL.path)
        }

        let relativeDirectory = ".xcircuite/validation/platform-capability/\(declaration.evidenceID)/\(UUID().uuidString.lowercased())"
        let requestedOutputDirectory = canonicalRoot.appending(
            path: relativeDirectory,
            directoryHint: .isDirectory
        )
        let outputDirectory = requestedOutputDirectory.standardizedFileURL.resolvingSymlinksInPath()
        guard outputDirectory.path.hasPrefix(canonicalRoot.path + "/"),
              !FileManager.default.fileExists(atPath: outputDirectory.path) else {
            throw XcircuitePlatformCapabilityTestRunnerError.persistenceFailure(
                "The fresh evidence output directory is unavailable or escapes the evidence root."
            )
        }
        do {
            try FileManager.default.createDirectory(
                at: outputDirectory,
                withIntermediateDirectories: true
            )
        } catch {
            throw XcircuitePlatformCapabilityTestRunnerError.persistenceFailure(
                error.localizedDescription
            )
        }

        let producer = try XcircuiteRuntimeProducerIdentity.current()
        var transcriptData = Data("STDOUT\n".utf8)
        transcriptData.append(result.standardOutputData)
        transcriptData.append(Data("\nSTDERR\n".utf8))
        transcriptData.append(result.standardErrorData)
        let transcriptPath = "\(relativeDirectory)/xcodebuild.log"
        let transcriptURL = canonicalRoot.appending(path: transcriptPath)
        do {
            try transcriptData.write(to: transcriptURL, options: .atomic)
        } catch {
            throw XcircuitePlatformCapabilityTestRunnerError.persistenceFailure(
                error.localizedDescription
            )
        }
        let digester = SHA256ContentDigester()
        let transcriptBinding = try makeBinding(
            logicalID: "\(declaration.evidenceID)-xcodebuild-transcript",
            relativePath: transcriptPath,
            role: .output,
            kind: .log,
            format: .text,
            evidenceRoot: canonicalRoot,
            producer: producer
        )
        let record = XcircuitePlatformCapabilityTestExecutionRecord(
            evidenceID: executedDeclaration.evidenceID,
            testFilter: executedDeclaration.testFilter,
            command: executedDeclaration.command,
            startedAt: startedAt.foundationDate,
            completedAt: completedAt.foundationDate,
            exitStatus: result.exitCode,
            transcriptArtifact: transcriptBinding
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let recordData = try encoder.encode(record)
        let recordPath = "\(relativeDirectory)/execution.json"
        let recordURL = canonicalRoot.appending(path: recordPath)
        do {
            try recordData.write(to: recordURL, options: .atomic)
        } catch {
            throw XcircuitePlatformCapabilityTestRunnerError.persistenceFailure(
                error.localizedDescription
            )
        }
        let recordBinding = try makeBinding(
            logicalID: "\(declaration.evidenceID)-execution-record",
            relativePath: recordPath,
            role: .output,
            kind: .report,
            format: .json,
            evidenceRoot: canonicalRoot,
            producer: producer
        )
        let invocation = try ExecutionInvocation.externalProcess(
            executable: "/usr/bin/perl",
            arguments: Array(executedDeclaration.command.dropFirst()),
            workingDirectory: executedDeclaration.packagePath
        )
        var evidence = executedDeclaration
        evidence.resultArtifact = recordBinding
        evidence.retainedArtifacts = [transcriptBinding]
        evidence.provenance = try ExecutionProvenance(
            producer: producer,
            supportingTools: [xcodebuildIdentity],
            invocation: invocation,
            environment: environment,
            startedAt: startedAt,
            completedAt: completedAt
        )
        evidence.exitStatus = result.exitCode
        let evidenceDigest = try digester.digest(
            data: encoder.encode(evidence),
            using: .sha256
        )

        return XcircuitePlatformCapabilityTestRun(
            evidence: evidence,
            verification: XcircuitePlatformCapabilityTestEvidenceVerification(
                evidenceID: declaration.evidenceID,
                resultArtifactID: recordBinding.reference.id,
                resultDigest: recordBinding.reference.digest,
                evidenceDigest: evidenceDigest,
                exitStatus: result.exitCode
            )
        )
    }

    private func measuredXcodebuildDigest(at executableURL: URL) throws -> ContentDigest {
        do {
            return try SHA256ContentDigester().digest(
                fileAt: executableURL,
                using: .sha256
            )
        } catch {
            throw XcircuitePlatformCapabilityTestRunnerError.xcodebuildExecutableUnavailable(
                path: executableURL.path,
                reason: error.localizedDescription
            )
        }
    }

    private func makeBinding(
        logicalID: String,
        relativePath: String,
        role: ArtifactRole,
        kind: ArtifactKind,
        format: ArtifactFormat,
        evidenceRoot: URL,
        producer: ProducerIdentity
    ) throws -> FlowArtifactBinding {
        let path = try ArtifactRelativePath(
            segments: relativePath.split(
                separator: "/",
                omittingEmptySubsequences: false
            ).map(String.init)
        )
        let locator = ArtifactLocator(
            location: try ArtifactLocation(workspaceRelativePath: relativePath),
            role: role,
            kind: kind,
            format: format
        )
        let reference = try LocalArtifactReferencer().reference(
            locator,
            relativeTo: evidenceRoot
        )
        return try FlowArtifactBinding(
            logicalID: logicalID,
            reference: reference,
            availability: .local(
                artifactID: reference.id,
                rootID: ArtifactRootID(rawValue: "platform-capability-evidence"),
                relativePath: path
            ),
            producer: producer
        )
    }

    private func measuredXcodebuildVersion(at executableURL: URL) async throws -> String {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = ["-version"]
        let outcome = try await runProcess(process)
        let lines = (outcome.standardOutput + "\n" + outcome.standardError)
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard outcome.exitCode == 0, !lines.isEmpty else {
            throw XcircuitePlatformCapabilityTestRunnerError.xcodebuildVersionProbeFailed(
                path: executableURL.path,
                exitStatus: outcome.exitCode
            )
        }
        return lines.joined(separator: " | ")
    }

    private func executionEnvironment(
        xcodebuildIdentity: ProducerIdentity,
        xcodebuildDigest: ContentDigest
    ) throws -> ExecutionEnvironmentFingerprint {
        #if arch(arm64)
        let architecture = "arm64"
        #elseif arch(x86_64)
        let architecture = "x86_64"
        #else
        throw XcircuitePlatformCapabilityTestRunnerError.invalidCommand
        #endif
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let platform = "macOS-\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        let toolchain = "\(xcodebuildIdentity.identifier)-\(xcodebuildIdentity.version)"
        let manifest = ExecutionEnvironmentManifest(
            platform: platform,
            architecture: architecture,
            toolchain: toolchain,
            xcodebuildDigest: xcodebuildDigest
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try ExecutionEnvironmentFingerprint(
            platform: platform,
            architecture: architecture,
            toolchain: toolchain,
            environmentDigest: try SHA256ContentDigester().digest(
                data: encoder.encode(manifest),
                using: .sha256
            )
        )
    }

    private func runProcess(_ process: Process) async throws -> TestProcessOutcome {
        do {
            let result = try await processRunner.run(process: process, control: nil)
            return TestProcessOutcome(exitCode: result.exitCode,
                standardOutputData: result.standardOutputData, standardErrorData: result.standardErrorData)
        } catch let error as TimedProcessError {
            try await FlowExecutionCancellationProbe.closeCleanup(after: error, timeoutSeconds: cleanupTimeoutSeconds)
            switch error {
            case .invalidConfiguration(let message), .launchFailed(_, let message):
                return TestProcessOutcome(exitCode: 127, standardOutputData: Data(), standardErrorData: Data(message.utf8))
            case .executionFailed(let failure):
                let exitCode: Int32
                switch failure.cause {
                case .cancelled: exitCode = 130
                case .timedOut: exitCode = 124
                default: exitCode = 125
                }
                return TestProcessOutcome(exitCode: exitCode, standardOutputData: failure.standardOutputData,
                    standardErrorData: failure.standardErrorData)
            }
        } catch {
            return TestProcessOutcome(exitCode: 125, standardOutputData: Data(), standardErrorData: Data(error.localizedDescription.utf8))
        }
    }

    private struct TestProcessOutcome: Sendable {
        let exitCode: Int32
        let standardOutputData: Data
        let standardErrorData: Data
        var standardOutput: String { String(decoding: standardOutputData, as: UTF8.self) }
        var standardError: String { String(decoding: standardErrorData, as: UTF8.self) }
    }

    private struct ExecutionEnvironmentManifest: Encodable {
        let platform: String
        let architecture: String
        let toolchain: String
        let xcodebuildDigest: ContentDigest
    }

}
