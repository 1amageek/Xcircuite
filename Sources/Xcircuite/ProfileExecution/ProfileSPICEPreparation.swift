import CircuiteFoundation
import CoreSpice
import CoreSpiceIO
import Foundation
import PDKCore
import PDKProfileAdmission
import PDKSourceCapture
import PDKSpiceProfileInspection

struct ProfileSPICEPreparation {
    struct Prepared: Sendable {
        let request: ProfileSimulationRequest
        let admitted: AdmittedPDKProfile
        let domain: PreparedNativeSPICESimulation
        let projection: PDKStageProjection
        let observation: ProfilePreparationObservation
        let resources: LocalPDKAdmissionResources
    }
    private struct Provider: SPICEExactSourceProviding {
        let sources: [SPICECheckedSource]
        func source(for binding: SPICEExactSourceBinding, work: any SPICESourceWorkAccounting,
                    maximumPageByteCount: UInt64) async throws -> SPICECheckedSource {
            guard let result = sources.first(where: { $0.binding == binding }) else { throw SPICEExactSourceError.undeclaredSource(binding.key) }
            return result
        }
    }
    let projectRoot: URL
    let workspaceSession: XcircuiteWorkspaceSession?
    let preparing: any SPICESimulationPreparing
    let nativePreparing: any SPICENativePreparing

    func prepare(_ request: ProfileSimulationRequest, stageID: String) async throws -> Prepared {
        guard request.schemaVersion == 1 else { throw ProfileExecutionError.invalidRequest("simulation request schema") }
        let admission = LocalPDKAdmissionResources(budget: request.profile.admissionBudget)
        defer { admission.close() }
        let parser = request.settings.parser()
        let registration = try PDKProfileInspectorRegistration(format: .spice,
            parserIdentity: LocalPDKSpiceProfileInspector.parserIdentity, policyIdentity: request.profile.inspectionPolicyIdentity,
            inspector: LocalPDKSpiceProfileInspector(policyIdentity: request.profile.inspectionPolicyIdentity,
                configuration: parser, maximumPageByteCount: request.settings.maximumPageByteCount))
        let admitted = try await ProfileExecutionAdmission(projectRoot: projectRoot, workspaceSession: workspaceSession)
            .admit(request.profile, inspectors: [registration], resources: admission)
        let domainResources = try request.settings.resources()
        var sources: [SPICECheckedSource] = []
        for input in admitted.sourceInputs {
            if sources.contains(where: { $0.binding.key == input.sourceKey }) { continue }
            let binding = SPICEExactSourceBinding(key: input.sourceKey, reference: input.reference)
            sources.append(try input.capture.withBytes {
                try SPICECheckedSource.admit(binding: binding, bytes: $0, resources: domainResources,
                                             maximumPageByteCount: request.settings.maximumPageByteCount)
            })
        }
        guard !sources.contains(where: { $0.binding.key == request.circuit.key }) else { throw ProfileExecutionError.invalidRequest("circuit source key aliases PDK") }
        let circuitURL = try request.circuit.binding.localLocator().location.resolvedFileURL(relativeTo: projectRoot)
        let circuitCapture = try await LocalPDKBoundedSourceCapturer().capture(reference: request.circuit.binding.reference,
            rootURL: circuitURL.deletingLastPathComponent(), rootID: ArtifactRootID(rawValue: "profile-circuit"),
            relativePath: ArtifactRelativePath(segments: [circuitURL.lastPathComponent]), budget: request.profile.accessBudget, resources: admission)
        let root = try circuitCapture.withBytes { try SPICECheckedSource.admit(
            binding: .init(key: request.circuit.key, reference: request.circuit.binding.reference), bytes: $0,
            resources: domainResources, maximumPageByteCount: request.settings.maximumPageByteCount) }
        let environment = try SPICEPreprocessingEnvironment.empty(policyIdentity: request.profile.inspectionPolicyIdentity,
            configuration: parser, resources: domainResources, maximumPageByteCount: request.settings.maximumPageByteCount)
        let input = try await preparing.prepare(.init(root: root, environment: environment,
            catalog: [root.binding] + sources.map(\.binding), routes: request.routes.map { try $0.domain() },
            provider: Provider(sources: sources), configuration: parser, analysisIndex: request.settings.analysisIndex,
            supplyBindings: request.settings.supplies.map { .init(sourceName: $0.sourceName,
                positiveNode: .init(id: $0.positiveNode), negativeNode: .init(id: $0.negativeNode)) },
            operatingPolicy: request.settings.operatingPolicy(), limits: request.settings.limits()), resources: domainResources)
        let native = try nativePreparing.prepare(input, limits: request.settings.nativeLimits())
        if let expected = request.expectedConfigurationIdentity, expected != native.configurationIdentity {
            throw ProfileExecutionError.preparationMismatch("configuration expectation")
        }
        let resources = LocalPDKAdmissionResources(budget: request.profile.consumptionBudget)
        let requirement = try PDKConsumerRequirement(stageID: stageID, requirementIDs: request.profile.requirementIDs,
            cornerIDs: request.profile.cornerIDs, configurationIdentity: native.configurationIdentity.hexadecimalValue, resources: resources)
        let projection = try projectPDKProfile(admitted, for: requirement, resources: resources)
        var observed: [PDKConsumedSource] = []
        var parameters: [[String: String]] = []
        for occurrence in input.sourceOccurrences {
            let source = occurrence.source
            let matches = admitted.sourceInputs.filter {
                $0.sourceKey == source.binding.key && $0.reference == source.binding.reference
                && $0.context.selectedSection == occurrence.selectedSection
                && $0.context.preprocessingIdentity == occurrence.environment.identity
            }
            let corners = Set(matches.map { $0.context.cornerID })
            guard corners.count <= 1 else { throw ProfileExecutionError.unsupportedScope("Ambiguous simulation source corner context") }
            let corner = matches.first?.context.cornerID
            let edge: PDKSourceDependency?
            if let parentID = occurrence.parentOccurrenceID {
                guard let parent = observed.first(where: { $0.occurrenceID == parentID.rawValue }),
                      let event = input.netlist.dependencyEvents.first(where: { $0.childOccurrenceID == occurrence.occurrenceID }),
                      let offset = occurrence.statementByteOffset, let ordinal = occurrence.statementOrdinal, let kind = occurrence.kind else {
                    throw ProfileExecutionError.preparationMismatch("actual source edge")
                }
                edge = try .init(parentSourceKey: parent.sourceKey, parentReference: parent.reference,
                    statementByteOffset: offset, statementOrdinal: ordinal, directiveKind: kind.rawValue,
                    literalRoute: event.path, childSourceKey: source.binding.key, childReference: source.binding.reference,
                    selectedSection: occurrence.selectedSection, preprocessingIdentity: occurrence.environment.identity,
                    lexicalOrder: UInt64(event.ordinal), resources: resources)
            } else { edge = nil }
            observed.append(try .init(occurrenceID: occurrence.occurrenceID.rawValue, sourceKey: source.binding.key,
                reference: source.binding.reference, cornerID: corner, selectedSection: occurrence.selectedSection,
                preprocessingIdentity: occurrence.environment.identity, parentOccurrenceID: occurrence.parentOccurrenceID?.rawValue,
                incomingDependency: edge, resources: resources))
            parameters.append(Dictionary(uniqueKeysWithValues: occurrence.environment.parameters.map { ($0.name, $0.expression) }))
        }
        var mappings: [PDKConsumedMapping] = []
        for model in input.netlist.models {
            guard let origin = model.origin, let id = origin.occurrenceID,
                  observed.contains(where: { $0.occurrenceID == id.rawValue && $0.sourceKey == origin.captureID }) else {
                throw ProfileExecutionError.preparationMismatch("actual model origin")
            }
            mappings.append(try .init(occurrenceID: id.rawValue, factKind: "devices", name: model.name,
                                     terminals: [], layerNumber: nil, layerPurpose: nil, resources: resources))
        }
        let domainObservation = try PDKExecutionSourceObservation(executionInputIdentity: input.sourceInputIdentity,
            configurationIdentity: native.configurationIdentity.hexadecimalValue,
            grammarPolicyIdentity: LocalPDKSpiceProfileInspector.parserIdentity + ":" + request.profile.inspectionPolicyIdentity,
            sources: observed, resources: resources)
        let schedule: [Double]
        switch input.configuration.analysis {
        case .op: schedule = [0]
        case .dc(_, let values, _): schedule = values
        case .transient(let config): schedule = [0, config.stopTime, config.maxTimeStep]
        }
        let observation = ProfilePreparationObservation(schemaVersion: 1, domain: "simulation",
            algorithmIdentity: native.algorithmIdentity, implementationIdentities: [native.algorithmIdentity, native.solverIdentity], profileIdentity: admitted.claim.semanticSelectionDigest,
            projectionIdentity: projection.identity, inputs: input.sourceOccurrences.map { $0.source.binding.reference },
            observation: domainObservation, mappings: mappings, inheritedParameters: parameters,
            actualSchedule: schedule, prescribedSupplies: input.configuration.prescribedSupplies,
            instanceConditions: input.configuration.instanceOperatingConditions.map { .init(instanceName: $0.instanceName,
                modelName: $0.modelName, temperatureCelsius: $0.temperatureCelsius,
                nominalTemperatureCelsius: $0.nominalTemperatureCelsius, temperatureOrigin: $0.temperatureOrigin,
                nominalTemperatureOrigin: $0.nominalTemperatureOrigin) }, characterization: [], libraryConsumption: [])
        return Prepared(request: request, admitted: admitted, domain: native, projection: projection, observation: observation, resources: resources)
    }
}
