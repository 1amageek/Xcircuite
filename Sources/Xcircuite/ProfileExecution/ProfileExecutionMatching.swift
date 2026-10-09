import CircuiteFoundation
import PDKCore
import PDKProfileAdmission

struct ProfileExecutionMatching {
    func claim(projection: PDKStageProjection, observation: PDKExecutionSourceObservation,
               mappings: [PDKConsumedMapping], evidence: ArtifactReference,
               resources: any PDKAdmissionResourceAccounting) throws -> PDKExecutionConsumptionClaim {
        var selected: [PDKConsumedSource] = []
        var bindings: [PDKExecutionSourceBinding] = []
        var entries: [PDKExecutionEntry] = []
        var indices: [UInt64: UInt64] = [:]
        for (index, expected) in projection.sources.enumerated() {
            try resources.check()
            let candidates = observation.sources.filter { actual in
                actual.sourceKey == expected.sourceKey && actual.reference == expected.reference && actual.cornerID == expected.cornerID
                && actual.selectedSection == expected.selectedSection && actual.preprocessingIdentity == expected.preprocessingIdentity
                && !indices.keys.contains(actual.occurrenceID)
            }
            guard let actual = candidates.first else { throw ProfileExecutionError.preparationMismatch("actual source/context: " + expected.sourceKey) }
            let scopedID = UInt64(index)
            let parentID: UInt64?
            let edge: PDKSourceDependency?
            if let expectedParent = expected.parentOccurrenceID {
                guard let actualParent = actual.parentOccurrenceID, indices[actualParent] == expectedParent else {
                    throw ProfileExecutionError.preparationMismatch("source parent: " + expected.sourceKey)
                }
                parentID = expectedParent; edge = actual.incomingDependency
            } else {
                parentID = nil; edge = nil
                let parent = observation.sources.first { $0.occurrenceID == actual.parentOccurrenceID }
                entries.append(try .init(profileRootOccurrenceID: scopedID, executionRootOccurrenceID: actual.occurrenceID,
                    externalParentOccurrenceID: actual.parentOccurrenceID, externalParentReference: parent?.reference,
                    incomingDependency: actual.incomingDependency, resources: resources))
            }
            selected.append(try .init(occurrenceID: scopedID, sourceKey: actual.sourceKey, reference: actual.reference,
                cornerID: actual.cornerID, selectedSection: actual.selectedSection, preprocessingIdentity: actual.preprocessingIdentity,
                parentOccurrenceID: parentID, incomingDependency: edge, resources: resources))
            bindings.append(try .init(profileOccurrenceID: scopedID, executionOccurrenceID: actual.occurrenceID, resources: resources))
            indices[actual.occurrenceID] = scopedID
        }
        let scopedMappings = try mappings.compactMap { mapping -> PDKConsumedMapping? in
            guard let occurrence = indices[mapping.occurrenceID] else { return nil }
            return try .init(occurrenceID: occurrence, factKind: mapping.factKind, name: mapping.name,
                             terminals: mapping.terminals, layerNumber: mapping.layerNumber, layerPurpose: mapping.layerPurpose, resources: resources)
        }
        // These are declaration selections joined to the checked actual source contexts, never observed runtime PVT.
        let corners = projection.profile.claim.corners.filter { projection.requirement.cornerIDs.contains($0.cornerID) }
        let selections = projection.profile.claim.selections.filter {
            projection.requirement.requirementIDs.contains($0.requirementID)
            && ($0.cornerID == nil || projection.requirement.cornerIDs.contains($0.cornerID!))
        }
        let scoped = try PDKConsumptionClaim(stageRequirement: projection.requirement,
            profileIdentity: projection.profile.claim.semanticSelectionDigest, expectedProjectionIdentity: projection.identity,
            actualSources: selected, actualMappings: scopedMappings, actualCorners: corners, actualSelections: selections,
            domainEvidenceReference: evidence, resources: resources)
        return try .init(scopedClaim: scoped, executionInputIdentity: observation.executionInputIdentity,
                         sourceBindings: bindings, entries: entries, resources: resources)
    }
}
