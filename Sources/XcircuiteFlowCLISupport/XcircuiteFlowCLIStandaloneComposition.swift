import CircuiteFoundationCrypto
import CircuiteFoundationFileSystem
import Foundation
import Xcircuite
import XcircuiteDatabaseProviders

struct XcircuiteFlowCLIStandaloneComposition: Sendable {
    let arguments: [String]
    let context: XcircuiteFlowCLIExecutionContext

    private let artifactRootCapability: ArtifactRootCapability?

    static func prepare(
        arguments: [String]
    ) async throws -> XcircuiteFlowCLIStandaloneComposition {
        guard let command = arguments.first,
              hostedCommands.contains(command) else {
            return XcircuiteFlowCLIStandaloneComposition(
                arguments: arguments,
                context: .unavailable,
                artifactRootCapability: nil
            )
        }
        let parsed = try parseCommonOptions(arguments: arguments)
        guard let configurationURL = parsed.configurationURL,
              let projectRoot = parsed.projectRoot,
              !parsed.isHelpRequest else {
            return XcircuiteFlowCLIStandaloneComposition(
                arguments: parsed.arguments,
                context: .unavailable,
                artifactRootCapability: nil
            )
        }

        let configuration: XcircuiteFlowCLIStandaloneDatabaseHostConfiguration
        do {
            configuration = try JSONDecoder().decode(
                XcircuiteFlowCLIStandaloneDatabaseHostConfiguration.self,
                from: Data(contentsOf: configurationURL)
            )
        } catch {
            throw XcircuiteFlowCLIError.databaseHostConfigurationFailed(
                String(describing: error)
            )
        }

        let standardizedProjectRoot = projectRoot.standardizedFileURL
        let artifactRootCapability: ArtifactRootCapability
        do {
            artifactRootCapability = try ArtifactRootCapability(
                rootID: configuration.artifactRootID,
                directoryURL: standardizedProjectRoot,
                digester: SHA256ContentDigester()
            )
        } catch {
            throw XcircuiteFlowCLIError.databaseHostConfigurationFailed(
                String(describing: error)
            )
        }

        do {
            let bindings = try configuration.providerProfiles.map { profile in
                let root = try validatedProviderRoot(
                    profile,
                    projectRoot: standardizedProjectRoot
                )
                switch profile.kind {
                case .managedLocalSQLite:
                    return XcircuiteDatabaseProviderBinding(
                        profileID: profile.profileID,
                        containerProvider: try
                            XcircuiteManagedLocalSQLiteContainerProvider(
                                rootDirectory: root
                            )
                    )
                }
            }
            let authorizer = XcircuiteFlowCLIConfiguredDatabaseAuthorizer(
                authorizationSubjectScopeID: configuration
                    .authorizationSubjectScopeID,
                availableAuthorization: configuration.availableAuthorization
            )
            let runtime = try XcircuiteWorkspaceRuntime(
                providerRegistry: XcircuiteDatabaseProviderRegistry(bindings),
                authorizationSubjectScopeID: configuration
                    .authorizationSubjectScopeID,
                authorizer: authorizer,
                artifactAccessor: artifactRootCapability,
                actualCellLoader: XcircuiteActualCellDatabaseLoaderFactory.make(projectRoot: standardizedProjectRoot)
            )
            let host = XcircuiteFlowCLIWorkspaceRuntimeHost(
                projectRoot: standardizedProjectRoot,
                runtime: runtime
            )
            return XcircuiteFlowCLIStandaloneComposition(
                arguments: parsed.arguments,
                context: XcircuiteFlowCLIExecutionContext(
                    databaseCreator: host,
                    databaseHost: host
                ),
                artifactRootCapability: artifactRootCapability
            )
        } catch {
            let configurationFailure = String(describing: error)
            do {
                try await artifactRootCapability.close().wait()
            } catch {
                throw XcircuiteFlowCLIError
                    .databaseHostConfigurationAndCleanupFailed(
                        configuration: configurationFailure,
                        cleanup: String(describing: error)
                    )
            }
            throw XcircuiteFlowCLIError.databaseHostConfigurationFailed(
                configurationFailure
            )
        }
    }

    func close() async throws {
        guard let artifactRootCapability else { return }
        try await artifactRootCapability.close().wait()
    }

    private static func validatedProviderRoot(
        _ profile: XcircuiteFlowCLIStandaloneDatabaseProviderProfile,
        projectRoot: URL
    ) throws -> URL {
        let root = URL(filePath: profile.rootDirectoryPath)
            .standardizedFileURL
        let metadataRoot = projectRoot
            .appending(path: ".xcircuite", directoryHint: .isDirectory)
            .standardizedFileURL
        let metadataPath = metadataRoot.path(percentEncoded: false)
        let rootPath = root.path(percentEncoded: false)
        guard rootPath != metadataPath,
              !rootPath.hasPrefix(metadataPath + "/") else {
            throw XcircuiteFlowCLIStandaloneDatabaseHostConfigurationError
                .providerRootInsideWorkspaceMetadata(
                    profileID: profile.profileID.rawValue,
                    path: rootPath
                )
        }
        return root
    }

    private static func parseCommonOptions(
        arguments: [String]
    ) throws -> ParsedCommonOptions {
        var stripped = [arguments[0]]
        var configurationURL: URL?
        var projectRoot: URL?
        var isHelpRequest = false
        var index = 1

        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
            case "--database-host-config":
                guard configurationURL == nil else {
                    throw XcircuiteFlowCLIError.invalidValue(
                        option: argument,
                        value: "duplicate option"
                    )
                }
                let valueIndex = index + 1
                guard valueIndex < arguments.count else {
                    throw XcircuiteFlowCLIError.missingValue(argument)
                }
                configurationURL = URL(filePath: arguments[valueIndex])
                index += 2
            case "--pretty":
                stripped.append(argument)
                index += 1
            case "--help", "-h":
                stripped.append(argument)
                isHelpRequest = true
                index += 1
            default:
                stripped.append(argument)
                guard argument.hasPrefix("--") else {
                    index += 1
                    continue
                }
                let valueIndex = index + 1
                guard valueIndex < arguments.count else {
                    index += 1
                    continue
                }
                let value = arguments[valueIndex]
                stripped.append(value)
                if argument == "--project-root" {
                    projectRoot = URL(filePath: value)
                }
                index += 2
            }
        }

        return ParsedCommonOptions(
            arguments: stripped,
            configurationURL: configurationURL,
            projectRoot: projectRoot,
            isHelpRequest: isHelpRequest
        )
    }

    private static let hostedCommands: Set<String> = [
        "run",
        "resume-run",
        "create-database",
        "open-database-mount",
        "resolve-database-edit-context",
        "query-database-snapshot",
        "serve-database",
        "diff-database-revisions",
        "assess-database-disjoint-merge",
        "publish-database-disjoint-merge",
        "export-database-revision",
        "retain-database-revision",
        "release-database-retention",
        "inspect-database-retention",
        "promote-candidate-reference",
        "reconcile-candidate-reference-promotion",
        "execute-candidate-plan",
        "run-numeric-repair-loop",
        "run-selected-suggested-action",
    ]
}

private struct ParsedCommonOptions {
    let arguments: [String]
    let configurationURL: URL?
    let projectRoot: URL?
    let isHelpRequest: Bool
}
