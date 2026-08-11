import Foundation
import CircuiteFoundation
import ReleaseCore
import Xcircuite

extension XcircuiteFlowCLICommand {
    static func inspectReleaseBundle(
        arguments: [String]
    ) async throws -> String {
        var parser = XcircuiteFlowCLIArgumentParser(arguments: arguments)
        var projectRoot: URL?
        var requestPath: URL?
        var pretty = false

        while let argument = parser.next() {
            switch argument {
            case "--project-root":
                projectRoot = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--request":
                requestPath = URL(
                    filePath: try parser.requiredValue(after: argument)
                )
            case "--pretty":
                pretty = true
            case "--help", "-h":
                return inspectReleaseBundleHelpText
            default:
                throw XcircuiteFlowCLIError.unknownOption(argument)
            }
        }
        guard let projectRoot else {
            throw XcircuiteFlowCLIError.missingOption("--project-root")
        }
        guard let requestPath else {
            throw XcircuiteFlowCLIError.missingOption("--request")
        }

        do {
            let request = try decodeJSONFile(
                XcircuiteFlowCLIReleaseInspectionRequest.self,
                from: requestPath,
                option: "--request"
            )
            let workspaceStore = try XcircuiteWorkspaceStore(
                projectRoot: projectRoot
            )
            let manifest = try await workspaceStore.loadRunManifest(
                runID: request.runID
            )
            guard manifest.artifacts.contains(request.bundleArtifact) else {
                throw XcircuiteFlowCLIError.releaseInspectionFailed(
                    "The exact release bundle binding is not retained by the selected run."
                )
            }
            _ = try await workspaceStore.verify(request.bundleArtifact)
            let bundle = try await workspaceStore.readJSON(
                ReleaseExactBundle.self,
                from: request.bundleArtifact
            )
            do {
                try DefaultReleaseExactBundleValidator().validate(bundle)
            } catch {
                throw XcircuiteFlowCLIError.releaseInspectionFailed(
                    "ReleaseEngine rejected the exact bundle: \(error)"
                )
            }

            let bindingsByIdentity = Dictionary(
                grouping: manifest.artifacts,
                by: \.reference.id
            )
            var verifiedContentIdentities: [ArtifactID] = []
            for identity in bundle.contentIdentities.sorted(by: {
                $0.description < $1.description
            }) {
                guard let bindings = bindingsByIdentity[identity],
                      let binding = bindings.sorted(by: {
                          $0.logicalID < $1.logicalID
                      }).first else {
                    throw XcircuiteFlowCLIError.releaseInspectionFailed(
                        "Release content identity '\(identity)' is not retained by the selected run."
                    )
                }
                _ = try await workspaceStore.verify(binding)
                verifiedContentIdentities.append(identity)
            }
            return try encode(
                XcircuiteFlowCLIReleaseInspectionOutput(
                    runID: request.runID,
                    bundleArtifact: request.bundleArtifact,
                    bundle: bundle,
                    verifiedContentIdentities: verifiedContentIdentities
                ),
                pretty: pretty
            )
        } catch let error as XcircuiteFlowCLIError {
            throw error
        } catch {
            throw XcircuiteFlowCLIError.releaseInspectionFailed(
                String(describing: error)
            )
        }
    }
}
