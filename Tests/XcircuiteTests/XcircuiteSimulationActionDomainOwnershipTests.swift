import CoreSpice
import Testing
@testable import Xcircuite

@Suite("Simulation action domain ownership")
struct XcircuiteSimulationActionDomainOwnershipTests {
    /// Operations that Xcircuite implements and must declare without help from CoreSpice.
    private static let ownedArtifacts: [String: Set<String>] = [
        "simulation.set-netlist-parameters": ["spice-netlist", "parameter-edit-report"],
        "simulation.summarize-run": ["simulation-summary"],
    ]

    @Test func planningOperationsDoNotDependOnTheToolCatalog() throws {
        let empty = XcircuiteActionDomain(
            schemaVersion: 1, domainID: "simulation-analysis", ownerPackages: ["CoreSpice"], operations: [])
        let domain = XcircuiteSimulationActionDomainSupplement().applying(to: empty)
        #expect(domain.ownerPackages == ["CoreSpice", "Xcircuite"])
        for (id, artifacts) in Self.ownedArtifacts {
            let operation = try #require(domain.operations.first { $0.operationID == id })
            #expect(Set(operation.producedArtifacts) == artifacts)
        }
        #expect(domain.operations.contains { $0.operationID == "simulation.metric-improvement-objective" })
    }

    @Test func snapshotDeclaresEachOperationOnceWithTheUsedCoreSpiceCatalog() throws {
        let snapshot = try XcircuiteActionDomainSnapshotBuilder().snapshot(
            runID: "ownership", generatedAt: "2026-12-29T00:00:00Z")
        let domain = try #require(snapshot.domains.first { $0.domainID == "simulation-analysis" })
        let ids = domain.operations.map(\.operationID)
        #expect(ids.count == Set(ids).count)
        for operation in CoreSpiceActionDomainExporter().snapshot().operations {
            #expect(ids.contains(operation.operationID))
        }
        for id in Self.ownedArtifacts.keys { #expect(ids.contains(id)) }
    }
}
