import Foundation
import Xcircuite

extension XcircuiteFlowCLICommand {
    static func initializeWorkspace(arguments: [String]) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return initializeWorkspaceHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }

        do {
            let store = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
            try await store.createWorkspace()
            let manifest = try await store.loadManifest()
            return try encode(
                XcircuiteDatabaseMountInspection(projectManifest: manifest),
                pretty: pretty
            )
        } catch {
            throw XcircuiteFlowCLIError.workspaceInitializationFailed(
                "Failed to initialize the workspace at \(projectRoot.path(percentEncoded: false)): \(error.localizedDescription)"
            )
        }
    }

    static func inspectDatabaseMounts(arguments: [String]) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return inspectDatabaseMountsHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }

        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }

        let store: XcircuiteWorkspaceStore
        do {
            store = try XcircuiteWorkspaceStore(projectRoot: projectRoot)
        } catch {
            throw XcircuiteFlowCLIError.readFailed(
                "Failed to open workspace at \(projectRoot.path(percentEncoded: false)): \(error.localizedDescription)"
            )
        }
        let manifest: XcircuiteProjectManifest
        do {
            manifest = try await store.loadManifest()
        } catch {
            throw XcircuiteFlowCLIError.readFailed(
                "Failed to load the canonical project manifest at \(projectRoot.path(percentEncoded: false)): \(error.localizedDescription)"
            )
        }
        return try encode(
            XcircuiteDatabaseMountInspection(projectManifest: manifest),
            pretty: pretty
        )
    }
}
