import CircuiteFoundation
import DesignFlowKernel
import Foundation
import ToolQualification

struct XcircuiteToolQualificationArtifactReader: ToolQualificationArtifactReading {
    private let bindingsByReference: [ArtifactReference: FlowArtifactBinding]
    private let infrastructure: any FlowRunInfrastructure

    init(
        expectedReferences: [ArtifactReference],
        bindings: [FlowArtifactBinding],
        infrastructure: any FlowRunInfrastructure
    ) throws {
        let expected = Set(expectedReferences)
        let grouped = Dictionary(grouping: bindings, by: \FlowArtifactBinding.reference)
        var selected: [ArtifactReference: FlowArtifactBinding] = [:]
        for reference in expected.sorted(by: Self.referenceOrder) {
            let matches = grouped[reference] ?? []
            guard !matches.isEmpty else {
                throw ToolProcessQualificationEvidenceBuildError
                    .artifactAvailabilityMissing(reference.id.description)
            }
            guard matches.count == 1, let binding = matches.first else {
                throw ToolProcessQualificationEvidenceBuildError.invalidInput(
                    "artifact \(reference.id.description) has \(matches.count) availability bindings"
                )
            }
            selected[reference] = binding
        }
        self.bindingsByReference = selected
        self.infrastructure = infrastructure
    }

    func verifiedData(for reference: ArtifactReference) async throws -> Data {
        guard let binding = bindingsByReference[reference] else {
            throw ToolProcessQualificationEvidenceBuildError
                .artifactAvailabilityMissing(reference.id.description)
        }
        let integrity = await infrastructure.verifyArtifact(binding)
        guard integrity.isVerified else {
            throw ToolProcessQualificationEvidenceBuildError.artifactIntegrityFailed(
                integrity.issues.map { issue in
                    issue.detail ?? issue.code.rawValue
                }.joined(separator: ", ")
            )
        }
        do {
            return try await infrastructure.loadArtifactContent(for: binding)
        } catch {
            throw ToolProcessQualificationEvidenceBuildError.artifactAccessFailed(
                String(describing: error)
            )
        }
    }

    private static func referenceOrder(
        _ lhs: ArtifactReference,
        _ rhs: ArtifactReference
    ) -> Bool {
        if lhs.id != rhs.id {
            return lhs.id.description < rhs.id.description
        }
        return String(describing: lhs.descriptor) < String(describing: rhs.descriptor)
    }
}
