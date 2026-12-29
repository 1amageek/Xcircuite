import CoreSpiceIO
import Foundation

public struct XcircuiteSPICENumericParameterPatcher:
    XcircuiteSPICENumericParameterPatching,
    Sendable
{
    private struct Target: Hashable {
        let instanceName: String
        let parameterName: String
    }

    public init() {}

    public func patch(
        source: Data,
        assignments: [XcircuiteParameterAssignment],
        fileName: String? = nil
    ) async throws(XcircuiteSPICENumericParameterPatchError)
        -> Data {
        guard !assignments.isEmpty else {
            throw .emptyAssignmentSet
        }
        let targets = try validatedTargets(assignments)
        guard let sourceText = String(data: source, encoding: .utf8) else {
            throw .invalidUTF8
        }
        let parsed: ParsedNetlist
        do {
            parsed = try await SPICEIO.parse(
                sourceText,
                fileName: fileName
            ).get()
        } catch {
            throw .sourceParseFailed(String(describing: error))
        }

        var components = parsed.components
        for (assignment, target) in zip(assignments, targets) {
            guard let componentIndex = components.firstIndex(where: {
                $0.name == target.instanceName
            }) else {
                throw .instanceNotFound(target.instanceName)
            }
            let component = components[componentIndex]
            guard component.parameters[target.parameterName] != nil else {
                throw .parameterNotFound(
                    instance: target.instanceName,
                    parameter: target.parameterName
                )
            }
            if component.passiveModelCandidate != nil,
               (component.type == .resistor && target.parameterName == "r")
                || (component.type == .capacitor && target.parameterName == "c") {
                throw .ambiguousPassivePrimaryValue(
                    instance: target.instanceName,
                    parameter: target.parameterName
                )
            }
            var parameters = component.parameters
            parameters[target.parameterName] = .numeric(assignment.value)
            components[componentIndex] = ParsedComponent(
                name: component.name,
                type: component.type,
                nodes: component.nodes,
                modelName: component.modelName,
                passiveModelCandidate: component.passiveModelCandidate,
                parameters: parameters,
                location: component.location
            )
        }

        let patched = ParsedNetlist(
            title: parsed.title,
            components: components,
            models: parsed.models,
            subcircuits: parsed.subcircuits,
            analyses: parsed.analyses,
            controls: parsed.controls,
            parameterDefinitions: parsed.parameterDefinitions,
            parameters: parsed.parameters,
            preprocessingEvents: parsed.preprocessingEvents,
            initialConditions: parsed.initialConditions,
            nodeSets: parsed.nodeSets,
            globalNodes: parsed.globalNodes,
            pvtCorners: parsed.pvtCorners,
            mcVariations: parsed.mcVariations,
            sourcePath: parsed.sourcePath
        )
        return Data(
                SPICESerializer().serialize(patched, options: .default).utf8
            )
    }

    private func validatedTargets(
        _ assignments: [XcircuiteParameterAssignment]
    ) throws(XcircuiteSPICENumericParameterPatchError) -> [Target] {
        var seen = Set<Target>()
        var targets: [Target] = []
        targets.reserveCapacity(assignments.count)
        for assignment in assignments {
            let declared = assignment.target
            guard declared.instanceName.contains(where: { !$0.isWhitespace }) else {
                throw .emptyInstanceName
            }
            guard declared.parameterName.contains(where: { !$0.isWhitespace }) else {
                throw .emptyParameterName(instance: declared.instanceName)
            }
            guard assignment.value.isFinite else {
                throw .nonFiniteValue(
                    instance: declared.instanceName,
                    parameter: declared.parameterName
                )
            }
            let target = Target(
                instanceName: declared.instanceName.lowercased(),
                parameterName: declared.parameterName.lowercased()
            )
            guard seen.insert(target).inserted else {
                throw .duplicateTarget(
                    instance: target.instanceName,
                    parameter: target.parameterName
                )
            }
            targets.append(target)
        }
        return targets
    }
}
