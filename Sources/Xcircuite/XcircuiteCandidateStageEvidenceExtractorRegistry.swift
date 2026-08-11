public struct XcircuiteCandidateStageEvidenceExtractorRegistry: Sendable {
    private let extractorsByStageID: [
        String: any XcircuiteCandidateStageEvidenceExtracting
    ]

    public init(
        extractors: [any XcircuiteCandidateStageEvidenceExtracting]
    ) throws {
        var byStageID: [String: any XcircuiteCandidateStageEvidenceExtracting] = [:]
        for extractor in extractors {
            guard !extractor.stageID.isEmpty else {
                throw XcircuiteCandidateStageEvidenceExtractorRegistryError.emptyStageID
            }
            guard !extractor.evidenceType.isEmpty else {
                throw XcircuiteCandidateStageEvidenceExtractorRegistryError
                    .emptyEvidenceType(extractor.stageID)
            }
            guard byStageID.updateValue(
                extractor,
                forKey: extractor.stageID
            ) == nil else {
                throw XcircuiteCandidateStageEvidenceExtractorRegistryError
                    .duplicateStageID(extractor.stageID)
            }
        }
        extractorsByStageID = byStageID
    }

    public func extractor(
        for stageID: String
    ) -> (any XcircuiteCandidateStageEvidenceExtracting)? {
        extractorsByStageID[stageID]
    }
}

public enum XcircuiteCandidateStageEvidenceExtractorRegistryError:
    Error, Sendable, Hashable {
    case emptyStageID
    case emptyEvidenceType(String)
    case duplicateStageID(String)
}
