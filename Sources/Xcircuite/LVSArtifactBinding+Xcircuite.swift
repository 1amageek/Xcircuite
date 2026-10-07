import CircuiteFoundation
import DesignFlowKernel
import Foundation
import LVSEngine

enum LVSFlowInputSlot: String {
    case layoutNetlist = "layout-netlist"
    case layout = "layout"
    case schematicNetlist = "schematic-netlist"
    case technology = "technology"
    case extractionProfile = "extraction-profile"
    case extractionDeck = "extraction-deck"
    case waiver = "waiver"
    case modelEquivalence = "model-equivalence"
    case terminalEquivalence = "terminal-equivalence"
    case devicePolicy = "device-policy"
}

extension FlowArtifactBinding {
    var lvsInputPurposeReference: ArtifactReference {
        ArtifactReference(
            id: reference.id,
            descriptor: ArtifactDescriptor(role: .input, kind: kind, format: format)
        )
    }

    func lvsArtifactBinding(
        for slot: LVSFlowInputSlot,
        relativeTo projectRoot: URL
    ) throws -> LVSArtifactBinding {
        if role == .output, producer == nil {
            throw LVSArtifactBindingError.producerMissing(slot.rawValue)
        }
        return try LVSArtifactBinding.local(
            logicalID: slot.rawValue,
            reference: lvsInputPurposeReference,
            fileURL: localLocator().location.resolvedFileURL(relativeTo: projectRoot),
            producer: producer
        )
    }
}
