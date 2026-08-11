import CoreSpiceIO
import Foundation

public struct XcircuiteSPICEStructuralTopCellProjector:
    XcircuiteSPICEStructuralTopCellProjecting,
    Sendable
{
    public init() {}

    public func project(
        source: Data,
        topCell: String,
        fileName: String? = nil
    ) async throws(XcircuiteSPICEStructuralTopCellProjectionError) -> Data {
        guard topCell.contains(where: { !$0.isWhitespace }) else {
            throw .emptyTopCell
        }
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

        let matchingTopCells = parsed.subcircuits.filter {
            $0.name.caseInsensitiveCompare(topCell) == .orderedSame
        }
        guard matchingTopCells.count <= 1 else {
            throw .ambiguousTopCell(topCell)
        }

        let projectedSubcircuits: [ParsedSubcircuit]
        if parsed.components.isEmpty {
            guard matchingTopCells.count == 1 else {
                throw .missingStructuralCircuit(topCell)
            }
            projectedSubcircuits = parsed.subcircuits
        } else {
            guard matchingTopCells.isEmpty else {
                throw .topCellConflictsWithTopLevelComponents(topCell)
            }
            let projectedTopCell = ParsedSubcircuit(
                name: topCell,
                ports: [],
                body: ParsedNetlistBody(components: parsed.components)
            )
            projectedSubcircuits = parsed.subcircuits + [projectedTopCell]
        }

        let projection = ParsedNetlist(
            title: "* Xcircuite exact candidate structural projection",
            models: parsed.models,
            subcircuits: projectedSubcircuits,
            parameterDefinitions: parsed.parameterDefinitions,
            parameters: parsed.parameters,
            globalNodes: parsed.globalNodes
        )
        return Data(
            SPICESerializer().serialize(projection, options: .default).utf8
        )
    }
}
