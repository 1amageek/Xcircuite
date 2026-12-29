import CircuiteFoundation
import DesignFlowKernel
import Foundation
import Xcircuite

extension XcircuiteFlowCLICommand {
    /// Creates an empty run that records the work of one author.
    static func createRun(arguments: [String]) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var runID: String?
        var author: String?
        var authorKind: FlowRunActor.Kind?
        var intent: String?
        var pretty = false
        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--run-id":
                runID = try parser.requiredValue(after: argument)
            case "--author":
                author = try parser.requiredValue(after: argument)
            case "--author-kind":
                let value = try parser.requiredValue(after: argument)
                guard let kind = FlowRunActor.Kind(rawValue: value) else {
                    throw XcircuiteFlowCLIError.invalidValue(option: argument, value: value)
                }
                authorKind = kind
            case "--intent":
                intent = try parser.requiredValue(after: argument)
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return createRunHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }
        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let runID else {
            throw XcircuiteFlowCLIError.missingOption("--run-id")
        }
        guard let author else {
            throw XcircuiteFlowCLIError.missingOption("--author")
        }
        guard let authorKind else {
            throw XcircuiteFlowCLIError.missingOption("--author-kind")
        }
        guard let intent else {
            throw XcircuiteFlowCLIError.missingOption("--intent")
        }
        let now = Date()
        let manifest = try FlowRunManifest(
            runID: runID,
            status: .created,
            actor: FlowRunActor(kind: authorKind, identifier: author),
            intent: intent,
            createdAt: now,
            updatedAt: now
        )
        let ledger = try await FlowRunLedgerCoordinator(
            persistence: try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        ).create(FlowRunLedger(runID: runID, runManifest: manifest, stages: []))
        return try encode(ledger.runManifest, pretty: pretty)
    }

    /// Retains one authored file as an immutable input of a run.
    static func retainRunInput(arguments: [String]) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var runID: String?
        var inputURL: URL?
        var logicalID: String?
        var kind: ArtifactKind?
        var format: ArtifactFormat?
        var pretty = false
        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(filePath: try parser.requiredValue(after: argument))
            case "--run-id":
                runID = try parser.requiredValue(after: argument)
            case "--input":
                inputURL = URL(filePath: try parser.requiredValue(after: argument))
            case "--logical-id":
                logicalID = try parser.requiredValue(after: argument)
            case "--kind":
                let value = try parser.requiredValue(after: argument)
                do {
                    kind = try ArtifactKind(rawValue: value)
                } catch {
                    throw XcircuiteFlowCLIError.invalidValue(option: argument, value: value)
                }
            case "--format":
                let value = try parser.requiredValue(after: argument)
                do {
                    format = try ArtifactFormat(rawValue: value)
                } catch {
                    throw XcircuiteFlowCLIError.invalidValue(option: argument, value: value)
                }
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return retainRunInputHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }
        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let runID else {
            throw XcircuiteFlowCLIError.missingOption("--run-id")
        }
        guard let inputURL else {
            throw XcircuiteFlowCLIError.missingOption("--input")
        }
        guard let logicalID else {
            throw XcircuiteFlowCLIError.missingOption("--logical-id")
        }
        guard let kind else {
            throw XcircuiteFlowCLIError.missingOption("--kind")
        }
        guard let format else {
            throw XcircuiteFlowCLIError.missingOption("--format")
        }
        let content = try readInputFileData(from: inputURL, option: "--input")
        let binding = try await XcircuiteWorkspaceStore(projectRoot: projectRoot)
            .persistArtifact(
                content: content,
                logicalID: logicalID,
                relativePath: try ArtifactRelativePath(segments: [
                    ".xcircuite",
                    "runs",
                    runID,
                    "inputs",
                    "authored",
                    logicalID,
                    inputURL.lastPathComponent,
                ]),
                descriptor: ArtifactDescriptor(role: .input, kind: kind, format: format),
                runID: runID,
                producer: nil,
                mode: .immutable
            )
        return try encode(binding, pretty: pretty)
    }
}
