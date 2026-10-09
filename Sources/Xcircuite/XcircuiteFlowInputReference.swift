import CircuiteFoundation
import DesignFlowKernel
import Foundation

public enum XcircuiteFlowInputReference: Sendable, Hashable, Codable {
    case path(String)
    case artifact(FlowArtifactBinding)
    case stageArtifact(StageArtifact)
    case stageRawArtifact(StageRawArtifact)

    public struct StageArtifact: Sendable, Hashable, Codable {
        public var stageID: String
        public var artifactID: String?
        public var kind: ArtifactKind?
        public var format: ArtifactFormat?
        public var pathSuffix: String?

        public init(
            stageID: String,
            artifactID: String? = nil,
            kind: ArtifactKind? = nil,
            format: ArtifactFormat? = nil,
            pathSuffix: String? = nil
        ) {
            self.stageID = stageID
            self.artifactID = artifactID
            self.kind = kind
            self.format = format
            self.pathSuffix = pathSuffix
        }
    }

    public struct StageRawArtifact: Sendable, Hashable, Codable {
        public var stageID: String
        public var relativePath: String

        public init(stageID: String, relativePath: String) {
            self.stageID = stageID
            self.relativePath = relativePath
        }
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case value
    }

    private enum Kind: String, Codable {
        case path
        case artifact
        case stageArtifact
        case stageRawArtifact
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(Kind.self, forKey: .kind)
        switch kind {
        case .path:
            self = .path(try container.decode(String.self, forKey: .value))
        case .artifact:
            self = .artifact(try container.decode(FlowArtifactBinding.self, forKey: .value))
        case .stageArtifact:
            self = .stageArtifact(try container.decode(StageArtifact.self, forKey: .value))
        case .stageRawArtifact:
            self = .stageRawArtifact(try container.decode(StageRawArtifact.self, forKey: .value))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .path(let path):
            try container.encode(Kind.path, forKey: .kind)
            try container.encode(path, forKey: .value)
        case .artifact(let artifact):
            try container.encode(Kind.artifact, forKey: .kind)
            try container.encode(artifact, forKey: .value)
        case .stageArtifact(let artifact):
            try container.encode(Kind.stageArtifact, forKey: .kind)
            try container.encode(artifact, forKey: .value)
        case .stageRawArtifact(let artifact):
            try container.encode(Kind.stageRawArtifact, forKey: .kind)
            try container.encode(artifact, forKey: .value)
        }
    }

    func resolve(
        projectRoot: URL,
        runDirectory: URL,
        infrastructure: any FlowRunInfrastructure
    ) async throws -> URL {
        switch self {
        case .path(let path):
            return try XcircuiteFlowRuntimeSpec.resolvePath(path, projectRoot: projectRoot)
        case .artifact(let reference):
            return try await resolveVerifiedArtifact(
                reference,
                projectRoot: projectRoot,
                infrastructure: infrastructure
            )
        case .stageArtifact(let artifact):
            return try await resolveStageArtifact(
                artifact,
                projectRoot: projectRoot,
                runDirectory: runDirectory,
                infrastructure: infrastructure
            )
        case .stageRawArtifact(let artifact):
            try FlowIdentifierValidator().validate(artifact.stageID, kind: .stageID)
            let components = try Self.validatedRelativePathComponents(artifact.relativePath)
            var url = Self.stageRawDirectory(runDirectory: runDirectory, stageID: artifact.stageID)
            for component in components {
                url = url.appending(path: component)
            }
            return url
        }
    }

    private func resolveVerifiedArtifact(
        _ binding: FlowArtifactBinding,
        projectRoot: URL,
        infrastructure: any FlowRunInfrastructure
    ) async throws -> URL {
        let integrity = await infrastructure.verifyArtifact(binding)
        try Self.requireVerified(integrity, binding: binding)
        return try Self.localURL(for: binding, projectRoot: projectRoot)
    }

    private static func requireVerified(
        _ integrity: ArtifactIntegrity,
        binding: FlowArtifactBinding
    ) throws {
        guard !integrity.isVerified else {
            return
        }
        guard let issue = integrity.issues.first else {
            throw XcircuiteRuntimeError.invalidInputReference(binding.path)
        }
        switch issue.code {
        case .missingFile:
            throw XcircuiteRuntimeError.inputReferenceMissing(binding.path)
        case .byteCountMismatch:
            throw XcircuiteRuntimeError.artifactReferenceByteCountMismatch(
                path: binding.path,
                expected: Int64(binding.reference.byteCount),
                actual: Int64(issue.actualByteCount ?? 0)
            )
        case .digestMismatch:
            throw XcircuiteRuntimeError.artifactReferenceDigestMismatch(
                path: binding.path,
                expected: binding.reference.digest.hexadecimalValue,
                actual: issue.actualDigest?.hexadecimalValue ?? "unknown"
            )
        default:
            throw XcircuiteRuntimeError.invalidInputReference(issue.detail ?? issue.code.rawValue)
        }
    }

    func resolveExisting(
        projectRoot: URL,
        runDirectory: URL,
        infrastructure: any FlowRunInfrastructure
    ) async throws -> URL {
        let url = try await resolve(
            projectRoot: projectRoot,
            runDirectory: runDirectory,
            infrastructure: infrastructure
        )
        if case .path(let path) = self {
            return try Self.validateExistingFile(
                url,
                containedBy: [projectRoot],
                missingPath: url.path(percentEncoded: false),
                invalidReference: path
            )
        }
        if case .stageRawArtifact(let artifact) = self {
            return try Self.validateExistingFile(
                url,
                containedBy: [
                    runDirectory,
                    Self.stageRawDirectory(runDirectory: runDirectory, stageID: artifact.stageID),
                ],
                missingPath: url.path(percentEncoded: false),
                invalidReference: artifact.relativePath
            )
        }
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            throw XcircuiteRuntimeError.inputReferenceMissing(url.path(percentEncoded: false))
        }
        return url
    }

    func resolveArtifactReference(
        projectRoot: URL,
        runDirectory: URL,
        infrastructure: any FlowRunInfrastructure,
        artifactID: String,
        kind: ArtifactKind,
        format: ArtifactFormat? = nil
    ) async throws -> FlowArtifactBinding {
        let binding: FlowArtifactBinding
        switch self {
        case .artifact(let providedReference):
            _ = try await resolveVerifiedArtifact(
                providedReference,
                projectRoot: projectRoot,
                infrastructure: infrastructure
            )
            binding = providedReference
        case .stageArtifact(let selector):
            binding = try await resolveStageArtifactReference(
                selector,
                projectRoot: projectRoot,
                runDirectory: runDirectory,
                infrastructure: infrastructure
            )
        case .path, .stageRawArtifact:
            let url = try await resolveExisting(
                projectRoot: projectRoot,
                runDirectory: runDirectory,
                infrastructure: infrastructure
            )
            binding = try StageArtifactReferenceBuilder().reference(
                for: url,
                projectRoot: projectRoot,
                artifactID: artifactID,
                role: .input,
                kind: kind,
                format: format ?? .unknown
            )
        }
        guard binding.kind == kind else {
            throw XcircuiteRuntimeError.invalidInputReference(
                "\(binding.path) must be \(kind.rawValue), but is \(binding.kind.rawValue)"
            )
        }
        if let format, binding.format != format {
            throw XcircuiteRuntimeError.invalidInputReference(
                "\(binding.path) must be \(kind.rawValue)/\(format.rawValue), but is \(binding.kind.rawValue)/\(binding.format.rawValue)"
            )
        }
        return binding
    }

    private static func validatedRelativePathComponents(_ path: String) throws -> [String] {
        guard !path.isEmpty else {
            throw XcircuiteRuntimeError.invalidInputReference(path)
        }
        guard !path.hasPrefix("/"), !path.hasPrefix("~") else {
            throw XcircuiteRuntimeError.invalidInputReference(path)
        }
        let components = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !components.contains(where: { $0.isEmpty || $0 == ".." }) else {
            throw XcircuiteRuntimeError.invalidInputReference(path)
        }
        return components
    }

    private func resolveStageArtifact(
        _ selector: StageArtifact,
        projectRoot: URL,
        runDirectory: URL,
        infrastructure: any FlowRunInfrastructure
    ) async throws -> URL {
        let binding = try await resolveStageArtifactReference(
            selector,
            projectRoot: projectRoot,
            runDirectory: runDirectory,
            infrastructure: infrastructure
        )
        return try Self.localURL(for: binding, projectRoot: projectRoot)
    }

    func resolveStageArtifactReference(
        _ selector: StageArtifact,
        projectRoot: URL,
        runDirectory: URL,
        infrastructure: any FlowRunInfrastructure,
        boundedRead: (@Sendable (FlowArtifactBinding) async throws -> Data)? = nil
    ) async throws -> FlowArtifactBinding {
        do {
            try XcircuiteStageArtifactBindingSelector().validate(selector)
        } catch {
            throw XcircuiteRuntimeError.invalidInputReference(
                String(describing: error)
            )
        }
        let stageDirectory = Self.stageDirectory(runDirectory: runDirectory, stageID: selector.stageID)
        let resultURL = stageDirectory.appending(path: "result.json")
        let trustedResultURL = try Self.validateExistingFile(
            resultURL,
            containedBy: [
                runDirectory,
                stageDirectory,
            ],
            missingPath: resultURL.path(percentEncoded: false),
            invalidReference: "stage result \(selector.stageID)"
        )
        let runID = runDirectory.lastPathComponent
        try FlowIdentifierValidator().validate(runID, kind: .runID)
        let ledger = try await infrastructure.loadRunLedger(runID: runID)
        guard ledger.runID == runID,
              ledger.runManifest.runID == runID else {
            throw XcircuiteRuntimeError.invalidInputReference(
                "stage result \(selector.stageID) belongs to an invalid run ledger"
            )
        }
        let retainedResultCandidates = ledger.artifacts.filter {
            $0.artifactID == "\(selector.stageID)-result"
                && $0.role == .output
                && $0.kind == .other
                && $0.format == .json
        }
        guard retainedResultCandidates.count == 1,
              let retainedResult = retainedResultCandidates.first else {
            throw XcircuiteRuntimeError.invalidInputReference(
                "stage result \(selector.stageID) is not uniquely retained by the run ledger"
            )
        }
        let retainedResultURL = try Self.localURL(for: retainedResult, projectRoot: projectRoot)
        guard retainedResultURL.resolvingSymlinksInPath().standardizedFileURL
                == trustedResultURL.resolvingSymlinksInPath().standardizedFileURL else {
            throw XcircuiteRuntimeError.invalidInputReference(
                "stage result \(selector.stageID) does not match its retained ledger location"
            )
        }
        let resultData: Data
        if let boundedRead {
            resultData = try await boundedRead(retainedResult)
        } else {
            let resultIntegrity = await infrastructure.verifyArtifact(retainedResult)
            try Self.requireVerified(resultIntegrity, binding: retainedResult)
            resultData = try await infrastructure.loadArtifactContent(for: retainedResult)
        }
        let result = try JSONDecoder().decode(FlowStageResult.self, from: resultData)
        guard result.stageID == selector.stageID,
              result.status == .succeeded else {
            throw XcircuiteRuntimeError.invalidInputReference(
                "stage result \(selector.stageID) must be a succeeded result for the selected stage"
            )
        }
        let binding: FlowArtifactBinding
        do {
            binding = try XcircuiteStageArtifactBindingSelector()
                .select(selector, from: result.artifacts)
        } catch .artifactNotFound(let stageID) {
            throw XcircuiteRuntimeError.artifactReferenceNotFound(
                stageID: stageID
            )
        } catch .artifactAmbiguous(let stageID, let matchCount) {
            throw XcircuiteRuntimeError.artifactReferenceAmbiguous(
                stageID: stageID,
                matchCount: matchCount
            )
        } catch let error {
            throw XcircuiteRuntimeError.invalidInputReference(
                String(describing: error)
            )
        }
        if let boundedRead {
            _ = try await boundedRead(binding)
        } else {
            let integrity = await infrastructure.verifyArtifact(binding)
            try Self.requireVerified(integrity, binding: binding)
        }
        _ = try Self.localURL(for: binding, projectRoot: projectRoot)
        return binding
    }

    private static func localURL(
        for binding: FlowArtifactBinding,
        projectRoot: URL
    ) throws -> URL {
        let path = try binding.requireLocalRelativePath().stringValue
        let url = projectRoot.appending(path: path).standardizedFileURL.resolvingSymlinksInPath()
        guard normalizedPath(url, isContainedBy: projectRoot.standardizedFileURL.resolvingSymlinksInPath()) else {
            throw XcircuiteRuntimeError.invalidInputReference(path)
        }
        return url
    }

    private static func stageDirectory(runDirectory: URL, stageID: String) -> URL {
        runDirectory
            .appending(path: "stages")
            .appending(path: stageID)
    }

    private static func stageRawDirectory(runDirectory: URL, stageID: String) -> URL {
        stageDirectory(runDirectory: runDirectory, stageID: stageID)
            .appending(path: "raw")
    }

    private static func validateExistingFile(
        _ url: URL,
        containedBy roots: [URL],
        missingPath: String,
        invalidReference: String
    ) throws -> URL {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            throw XcircuiteRuntimeError.inputReferenceMissing(missingPath)
        }
        let resolvedURL = url.resolvingSymlinksInPath().standardizedFileURL
        for root in roots {
            let resolvedRoot = root.resolvingSymlinksInPath().standardizedFileURL
            guard Self.normalizedPath(resolvedURL, isContainedBy: resolvedRoot) else {
                throw XcircuiteRuntimeError.invalidInputReference(invalidReference)
            }
        }
        return resolvedURL
    }

    private static func normalizedPath(_ url: URL, isContainedBy root: URL) -> Bool {
        let path = normalizedPath(url)
        let rootPath = normalizedPath(root)
        return path == rootPath || path.hasPrefix("\(rootPath)/")
    }

    private static func normalizedPath(_ url: URL) -> String {
        var path = url.path(percentEncoded: false)
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }
}
