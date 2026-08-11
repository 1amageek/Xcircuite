import Foundation
import LVSEngine
import Testing
@testable import Xcircuite

@Suite("SPICE structural top-cell projector")
struct XcircuiteSPICEStructuralTopCellProjectorTests {
    @Test("projects a simulation deck into an LVS structural top cell")
    func projectsTopLevelCircuit() async throws {
        let source = Data(
            """
            Candidate simulation deck
            V1 in 0 dc 1
            R1 in 0 1k
            .op
            .meas op vfinal find V(in) at=0
            .end
            """.utf8
        )

        let projected = try await XcircuiteSPICEStructuralTopCellProjector()
            .project(source: source, topCell: "top", fileName: "source.spice")
        let text = try #require(String(data: projected, encoding: .utf8))

        #expect(text.contains(".subckt top"))
        #expect(text.contains("r1 in 0 r=1.0k"))
        #expect(!text.contains(".meas"))
        #expect(!text.contains(".op"))

        let root = FileManager.default.temporaryDirectory.appending(
            path: "XcircuiteSPICEStructuralTopCellProjectorTests-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        defer {
            do {
                try FileManager.default.removeItem(at: root)
            } catch {
                Issue.record("Failed to remove structural projection fixture: \(error)")
            }
        }
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        let url = root.appending(path: "projected.spice")
        try projected.write(to: url)
        let parsed = try NativeSPICENetlistParser().parse(
            url: url,
            expectedTopCell: "top"
        )
        #expect(Set(parsed.components.map(\.name)) == ["v1", "r1"])
    }

    @Test("rejects an ambiguous source-level top cell")
    func rejectsTopCellConflict() async throws {
        let source = Data(
            """
            Conflicting candidate deck
            .subckt top
            R1 in 0 1k
            .ends top
            V1 in 0 dc 1
            .end
            """.utf8
        )

        do {
            _ = try await XcircuiteSPICEStructuralTopCellProjector().project(
                source: source,
                topCell: "top",
                fileName: "conflict.spice"
            )
            Issue.record("The conflicting top-cell source was projected.")
        } catch let error {
            #expect(error == .topCellConflictsWithTopLevelComponents("top"))
        }
    }
}
