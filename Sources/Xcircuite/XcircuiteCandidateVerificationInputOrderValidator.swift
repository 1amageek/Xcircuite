struct XcircuiteCandidateVerificationInputOrderValidator: Sendable {
    func validate(
        declarationsByStageID: [
            String: [XcircuiteCandidateVerificationInputDeclaration]
        ],
        orderedStageIDs: [String]
    ) throws(XcircuiteCandidateVerificationInputOrderError) {
        let positions = Dictionary(
            uniqueKeysWithValues: orderedStageIDs.enumerated().map {
                ($0.element, $0.offset)
            }
        )
        for (consumerStageID, declarations) in declarationsByStageID {
            guard let consumerPosition = positions[consumerStageID] else {
                continue
            }
            for declaration in declarations {
                guard case .stageArtifact(let selector) = declaration else {
                    continue
                }
                guard let sourcePosition = positions[selector.stageID],
                      sourcePosition < consumerPosition else {
                    throw .sourceNotBeforeConsumer(
                        sourceStageID: selector.stageID,
                        consumerStageID: consumerStageID
                    )
                }
            }
        }
    }
}
