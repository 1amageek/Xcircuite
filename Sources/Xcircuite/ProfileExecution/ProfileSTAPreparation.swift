import CircuiteFoundation
import Foundation
import PDKCore
import PDKProfileAdmission
import PDKSourceCapture
import STAEngine
import TimingCore
import TimingPDKProfileInspection

struct ProfileSTAPreparation {
    struct Prepared: Sendable {
        let request: ProfileSTARequest
        let admitted: AdmittedPDKProfile
        let domain: PreparedSTAExecution
        let projection: PDKStageProjection
        let observation: ProfilePreparationObservation
        let resources: LocalPDKAdmissionResources
        let capturedInputs: [ArtifactReference: Data]
        let capturedInputReservations: [PDKAdmissionReservation]
    }
    let projectRoot: URL
    let workspaceSession: XcircuiteWorkspaceSession?
    let preparing: any STAExecutionPreparing

    func prepare(_ request: ProfileSTARequest, stageID: String) async throws -> Prepared {
        guard request.schemaVersion == 1, request.request.requestedCornerIDs == request.profile.cornerIDs,
              request.request.pdkManifest.reference == request.profile.manifest.reference else {
            throw ProfileExecutionError.invalidRequest("STA request schema/manifest/corners")
        }
        let admission = LocalPDKAdmissionResources(budget: request.profile.admissionBudget)
        defer { admission.close() }
        let limits = try LibertySourceParseLimits(maximumNestingDepth: 64)
        let session = TimingPDKProfileInspectionSession(limits: limits)
        let admitted: AdmittedPDKProfile
        let catalog: TimingInspectedLibertySources
        do {
            let registration = try PDKProfileInspectorRegistration(format: .liberty,
                parserIdentity: TimingInspectedLibertySources.parserIdentity,
                policyIdentity: request.profile.inspectionPolicyIdentity, inspector: session)
            admitted = try await ProfileExecutionAdmission(projectRoot: projectRoot, workspaceSession: workspaceSession)
                .admit(request.profile, inspectors: [registration], resources: admission)
            catalog = try await session.retainedSources(for: admitted)
        } catch {
            await session.shutdown()
            throw error
        }
        await session.shutdown()
        let resources = LocalPDKAdmissionResources(budget: request.profile.consumptionBudget)
        let executionLimits = try STAExecutionLimits()
                var capturedInputs: [ArtifactReference: Data] = [:]
        var reservations: [PDKAdmissionReservation] = []
        var byteCount: UInt64 = 0
        for binding in request.request.artifactBindings {
            guard binding.byteCount <= executionLimits.maximumInputBytes - byteCount else {
                throw ProfileExecutionError.invalidRequest("timing input byte ceiling")
            }
            byteCount += binding.byteCount
            reservations.append(try resources.reserve(.init(dimension: .liveOwnedBytes, amount: max(1, binding.byteCount))))
            _ = try resources.reserve(.init(dimension: .parserWork, amount: max(1, binding.byteCount)))
            if binding.reference == admitted.manifest.reference {
                capturedInputs[binding.reference] = admitted.manifest.source.withBytes { $0.withUnsafeBufferPointer { Data(buffer: $0) } }
            } else if let source = admitted.sourceInputs.first(where: { $0.reference == binding.reference }) {
                capturedInputs[binding.reference] = source.capture.withBytes { $0.withUnsafeBufferPointer { Data(buffer: $0) } }
            } else {
                let local = try binding.requireLocalAvailability()
                let root: URL
                switch local.rootID.rawValue {
                case TimingArtifactBinding.workspaceRootIdentifier: root = projectRoot
                case TimingArtifactBinding.localFileSystemRootIdentifier: root = URL(filePath: "/")
                default: throw ProfileExecutionError.invalidRequest("unregistered timing input root")
                }
                let access = request.profile.accessBudget
                let bounded = try ArtifactAccessBudget(maximumPageByteCount: min(access.maximumPageByteCount, max(1, binding.byteCount)),
                    maximumTotalByteCount: min(access.maximumTotalByteCount, max(1, binding.byteCount)),
                    maximumPageCount: access.maximumPageCount, maximumWorkUnitCount: access.maximumWorkUnitCount,
                    maximumDurationNanoseconds: access.maximumDurationNanoseconds)
                let capture = try await LocalPDKBoundedSourceCapturer().capture(reference: binding.reference,
                    rootURL: root, rootID: local.rootID, relativePath: local.relativePath,
                    budget: bounded, resources: resources)
                capturedInputs[binding.reference] = capture.withBytes { $0.withUnsafeBufferPointer { Data(buffer: $0) } }
            }
        }
        let domain = try await preparing.prepare(request.request, resources: .init(reader: ProfileTimingArtifactReader(data: capturedInputs), inspectedSources: catalog,
            sourceLimits: limits, sourceResources: STALibertyResources(), limits: executionLimits))
        let requirement = try PDKConsumerRequirement(stageID: stageID, requirementIDs: request.profile.requirementIDs,
            cornerIDs: request.profile.cornerIDs, configurationIdentity: domain.configurationDigest.hexadecimalValue, resources: resources)
        let projection = try projectPDKProfile(admitted, for: requirement, resources: resources)
        var observed: [PDKConsumedSource] = []
        var mappings: [PDKConsumedMapping] = []
        // Preserve the retained grammar occurrence order while joining the domain's actual selections.
        for source in catalog.sourceInputs {
            let candidates = domain.libraryConsumption.filter {
                $0.source == source.reference && $0.cornerID == source.context.cornerID
            }
            if candidates.isEmpty { continue }
            guard candidates.count == 1, let consumption = candidates.first, source.incomingEvent == nil else {
                throw ProfileExecutionError.preparationMismatch("STA library context")
            }
            let id = UInt64(observed.count)
            observed.append(try .init(occurrenceID: id, sourceKey: source.sourceKey, reference: source.reference,
                cornerID: consumption.cornerID, selectedSection: source.context.selectedSection,
                preprocessingIdentity: source.context.preprocessingIdentity, parentOccurrenceID: nil, incomingDependency: nil, resources: resources))
            for (kind, names) in [("cells", consumption.cellNames), ("pins", consumption.pinNames)] {
                for name in names { mappings.append(try .init(occurrenceID: id, factKind: kind, name: name,
                    terminals: kind == "cells" ? consumption.pinNames.filter { $0.hasPrefix(name + ".") }.map { String($0.dropFirst(name.count + 1)) } : [],
                    layerNumber: nil, layerPurpose: nil, resources: resources)) }
            }
        }
        guard observed.count == domain.libraryConsumption.count else {
            throw ProfileExecutionError.preparationMismatch("STA actual selection is absent from retained grammar owners")
        }
        // Non-PDK inputs stay in the domain's complete input identity and this observation table.
        for (index, reference) in domain.inputReferences.enumerated() where !observed.contains(where: { $0.reference == reference }) {
            observed.append(try .init(occurrenceID: UInt64(observed.count), sourceKey: "timing-input-\(index)", reference: reference,
                cornerID: nil, selectedSection: nil, preprocessingIdentity: domain.grammarPolicyIdentity,
                parentOccurrenceID: nil, incomingDependency: nil, resources: resources))
        }
        let observation = try PDKExecutionSourceObservation(executionInputIdentity: domain.executionInputIdentity,
            configurationIdentity: domain.configurationDigest.hexadecimalValue,
            grammarPolicyIdentity: domain.grammarPolicyIdentity + ":" + request.profile.inspectionPolicyIdentity,
            sources: observed, resources: resources)
        return Prepared(request: request, admitted: admitted, domain: domain, projection: projection,
            observation: .init(schemaVersion: 1, domain: "sta", algorithmIdentity: domain.effectiveConfiguration.algorithmIdentity,
                implementationIdentities: [domain.effectiveConfiguration.algorithmIdentity],
                profileIdentity: admitted.claim.semanticSelectionDigest, projectionIdentity: projection.identity,
                inputs: domain.inputReferences, observation: observation, mappings: mappings, inheritedParameters: [],
                actualSchedule: [], prescribedSupplies: [], instanceConditions: [], characterization: domain.characterization,
                libraryConsumption: domain.libraryConsumption, evaluationProvenance: nil), resources: resources, capturedInputs: capturedInputs, capturedInputReservations: reservations)
    }
}
