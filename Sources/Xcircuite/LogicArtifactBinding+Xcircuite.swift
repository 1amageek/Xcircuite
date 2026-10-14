import CircuiteFoundation
import CircuiteFoundationFoundation
import DesignFlowKernel
import Foundation
import LogicEngineCore

enum LogicArtifactFlowBindingError: Error, LocalizedError, Equatable {
    case identityMismatch(logicalID: String)
    case unsupportedInputRoot(String)
    case outputMustBeProjectRelative
    case missingLogicalID(artifactID: String)
    case staleLogicalIDProjection(logicalID: String)
    case duplicateLogicalID(String)

    var errorDescription: String? {
        switch self {
        case .identityMismatch(let logicalID):
            "Logic artifact \(logicalID) does not match its materialized content."
        case .unsupportedInputRoot(let rootID):
            "Logic input artifact uses unsupported flow root \(rootID)."
        case .outputMustBeProjectRelative:
            "Logic output artifact must use a project-relative materialization."
        case .missingLogicalID(let artifactID):
            "Logic output artifact \(artifactID) has no typed flow logical ID projection."
        case .staleLogicalIDProjection(let logicalID):
            "Logic flow logical ID \(logicalID) does not identify a returned engine artifact."
        case .duplicateLogicalID(let logicalID):
            "Logic flow logical ID \(logicalID) identifies more than one returned engine artifact."
        }
    }
}

extension FlowArtifactBinding {
    func logicArtifactBinding() throws -> LogicArtifactBinding {
        let logicAvailability: ArtifactAvailability
        switch availability {
        case .local(let artifactID, let rootID, let relativePath):
            guard rootID.rawValue == "xcircuite-project" else {
                throw LogicArtifactFlowBindingError.unsupportedInputRoot(rootID.rawValue)
            }
            logicAvailability = .local(
                artifactID: artifactID,
                rootID: try ArtifactRootID(
                    rawValue: LogicArtifactBinding.workspaceRootIdentifier
                ),
                relativePath: relativePath
            )
        case .service:
            logicAvailability = availability
        }
        return try LogicArtifactBinding(
            reference: reference,
            availability: logicAvailability
        )
    }
}

extension LogicArtifactBinding {
    func flowArtifactBinding(
        logicalID: String,
        producer: ProducerIdentity?,
        projectRoot: URL
    ) throws -> FlowArtifactBinding {
        guard case .local(_, let rootID, _) = availability,
              rootID.rawValue == Self.workspaceRootIdentifier else {
            throw LogicArtifactFlowBindingError.outputMustBeProjectRelative
        }
        let url = try localFileURL(relativeTo: projectRoot, outputRoot: nil)
        return try measuredFlowBinding(logicalID: logicalID, producer: producer, url: url, projectRoot: projectRoot)
    }

    func flowConsumedArtifactBinding(logicalID: String, projectRoot: URL, outputRoot: URL) throws -> FlowArtifactBinding {
        let url = try localFileURL(relativeTo: projectRoot, outputRoot: outputRoot)
        return try measuredFlowBinding(logicalID: logicalID, producer: nil, url: url, projectRoot: projectRoot)
    }

    private func measuredFlowBinding(
        logicalID: String,
        producer: ProducerIdentity?,
        url: URL,
        projectRoot: URL
    ) throws -> FlowArtifactBinding {
        let measured = try StageArtifactReferenceBuilder().reference(
            for: url,
            projectRoot: projectRoot,
            artifactID: logicalID,
            role: descriptor.role,
            kind: descriptor.kind,
            format: descriptor.format,
            producer: producer
        )
        guard measured.reference == reference else {
            throw LogicArtifactFlowBindingError.identityMismatch(logicalID: logicalID)
        }
        return measured
    }
}
