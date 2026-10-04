import Foundation
import LayoutCore
import LayoutTech
import PhysicalDesignCore
import Testing
@testable import Xcircuite

@Suite("Source electrical pin access")
struct ElectricalStandardPinAccessTests {
    @Test("a source port selects its existing terminal instead of its center", .timeLimit(.minutes(1)))
    func existingTerminalIsAuthority() throws {
        let snapshot = try build(scenario: "valid")
        let pin = try #require(snapshot.pins.first)
        #expect(pin.x == 0 && pin.y == 0)
        #expect(pin.name == "A" && pin.netID == "N" && pin.direction == "input")
        #expect(pin.accessLayer == 1)
        let declaredNet = try #require(snapshot.nets.first { $0.id == "N" })
        #expect(declaredNet.pinIDs == [pin.id])
        let bytes = Data(try #require(snapshot.metadata["sourcePinAccess"]).utf8)
        let records = try #require(JSONSerialization.jsonObject(with: bytes) as? [[String: Any]])
        let access = try #require(records.first)
        #expect(access["sourceWireID"] as? String == snapshot.routes.first?.id)
        #expect(access["sourceEndpointOrdinal"] as? Int == 0)
    }

    @Test("missing, multiple, conflicting or undirected source access is refused", .timeLimit(.minutes(1)),
          arguments: ["none", "multiple", "direction", "conflict", "rectangle"])
    func unavailableAccessIsTyped(scenario: String) throws {
        do {
            _ = try build(scenario: scenario)
            Issue.record("Unavailable source access produced a snapshot: \(scenario)")
        } catch let error as ElectricalStandardLayoutImportError {
            guard case .pinAccessUnavailable = error else {
                Issue.record("Wrong source admission failure: \(error)")
                return
            }
        }
    }

    @Test("source contact capture cancellation remains cancellation", .timeLimit(.minutes(1)))
    func captureCancellationIsPreserved() async throws {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try build(scenario: "valid")
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    private func build(scenario: String) throws -> PhysicalDesignSnapshot {
        let net = LayoutNet(name: "N"), other = LayoutNet(name: "M")
        let layer = LayoutLayerID(name: "M1", purpose: "drawing")
        let wireGeometry: LayoutGeometry = scenario == "rectangle"
            ? .rect(.init(origin: .init(x: -0.5, y: -0.5), size: .init(width: 11, height: 1)))
            : .path(.init(points: [.zero, .init(x: 10, y: 0)], width: 1, endCap: .extend))
        let wire = LayoutShape(layer: layer, netID: net.id, geometry: wireGeometry)
        let center = scenario == "multiple" ? 5.0 : scenario == "none" ? 4.0 : 0.2
        let size = scenario == "multiple" ? 12.0 : 0.4
        let pin = LayoutPin(name: "A", position: .init(x: center, y: 0),
            size: .init(width: size, height: 0.2), layer: layer,
            netID: scenario == "conflict" ? other.id : net.id,
            direction: scenario == "direction" ? nil : .input)
        let cell = LayoutCell(name: "top", shapes: [wire], pins: [pin], nets: [net, other])
        return try ElectricalStandardLayoutSnapshotBuilder().build(
            document: .init(name: "source", cells: [cell], topCellID: cell.id),
            technology: .standard(), sourceFormat: "explicit-canonical-source")
    }
}
