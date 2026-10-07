import DEF
import Foundation
import LayoutCore
import LayoutTech
import PhysicalDesignCore
import Testing
import Xcircuite

@Suite("Exact source electrical cell frames", .timeLimit(.minutes(1)))
struct ElectricalStandardCellFrameTests {
    @Test(arguments: [DEFOrientation.n, .s, .w, .e, .fn, .fs, .fw, .fe])
    func retainsLEFFrameUnderCanonicalOrthogonalPose(orientation: DEFOrientation) throws {
        // These are supplied canonical poses. N also reproduces the actual DEF counterexample.
        // Expected bounds follow integer corner permutations of [0,1800] x [0,8900].
        let pose: (angle: Double, mirrorY: Bool, x: Int64, y: Int64, width: Int64, height: Int64)
        switch orientation {
        case .n:  pose = (0, false, 10400, 10000, 1800, 8900)
        case .s:  pose = (180, false, 8600, 1100, 1800, 8900)
        case .w:  pose = (90, false, 1500, 10000, 8900, 1800)
        case .e:  pose = (270, false, 10400, 8200, 8900, 1800)
        case .fn: pose = (180, true, 8600, 10000, 1800, 8900)
        case .fs: pose = (0, true, 10400, 1100, 1800, 8900)
        case .fw: pose = (90, true, 10400, 10000, 8900, 1800)
        case .fe: pose = (270, true, 1500, 8200, 8900, 1800)
        }
        let document = sourceDocument(transform: .init(
            translation: .init(x: 10.4, y: 10), rotationDegrees: pose.angle, mirrorY: pose.mirrorY))
        let snapshot = try build(document)
        let cell = try #require(snapshot.cells.first)
        #expect(snapshot.cells.count == 1)
        #expect(cell.id == "U1" && cell.master == "INV" && cell.placed)
        #expect(cell.orientation == orientation)
        #expect(cell.x == pose.x && cell.y == pose.y)
        #expect(cell.width == pose.width && cell.height == pose.height)
        #expect(snapshot.unitsPerMicron == 1000)
        #expect(snapshot.routes.count == 1 && snapshot.routes[0].netID == "N")
    }

    @Test func retainsMirrorAtLargeExactFullTurnAngle() throws {
        // Full turns preserve mirrorX. Adding 180 to this source angle would lose the mirror at Double precision.
        let document = sourceDocument(transform: .init(translation: .init(x: 10.4, y: 10),
            rotationDegrees: 360 * Double(UInt64(1) << 54), mirrorX: true))
        let cell = try #require(build(document).cells.first)
        #expect(cell.id == "U1" && cell.master == "INV" && cell.placed)
        #expect(cell.orientation == .fn)
        #expect(cell.x == 8600 && cell.y == 10000)
        #expect(cell.width == 1800 && cell.height == 8900)
    }

    @Test(arguments: ["rectangle", "polygon"])
    func retainsFrameFromOriginalNonLEFGeometry(profile: String) throws {
        let geometry: LayoutGeometry
        if profile == "rectangle" {
            // Source origin 10400,2200 and dimensions 1800,8900 DBU; Double 10.4+1.8 is not a new source.
            geometry = .rect(.init(origin: .init(x: 10.4, y: 2.2),
                size: .init(width: 1.8, height: 8.9)))
        } else {
            geometry = .polygon(.init(points: [
                .init(x: 10.4, y: 2.2), .init(x: 12.2, y: 2.2),
                .init(x: 12.2, y: 11.1), .init(x: 10.4, y: 11.1),
            ]))
        }
        let snapshot = try build(sourceDocument(properties: [:], geometry: geometry))
        let cell = try #require(snapshot.cells.first)
        #expect(cell.id == "U1" && cell.master == "INV" && cell.orientation == .n)
        #expect(cell.x == 20800 && cell.y == 12200)
        #expect(cell.width == 1800 && cell.height == 8900)
    }

    @Test func retainsSourceArrayStepsInIntegerRowMajorOrder() throws {
        let document = sourceDocument(repetition: .init(columns: 2, rows: 2,
            columnStep: .init(x: 1.8, y: 0), rowStep: .init(x: 0, y: 8.9)))
        let cells = try build(document).cells
        #expect(cells.map(\.id) == ["U1#0", "U1#1", "U1#2", "U1#3"])
        #expect(cells.map(\.x) == [10400, 12200, 10400, 12200])
        #expect(cells.map(\.y) == [10000, 10000, 18900, 18900])
        #expect(cells.allSatisfy {
            $0.master == "INV" && $0.width == 1800 && $0.height == 8900 && $0.orientation == .n && $0.placed
        })
    }

    @Test(arguments: ["off-grid-size", "off-grid-translation", "angle", "magnification", "overflow", "near-orthogonal-mirror"])
    func rejectsNonRepresentableSourceFrame(scenario: String) throws {
        var properties = Self.lefSize
        var transform = LayoutTransform(translation: .init(x: 10.4, y: 10))
        switch scenario {
        case "off-grid-size": properties["lef.macro.widthMicrometers"] = "1.8005"
        case "off-grid-translation": transform.translation.x = 10.4005
        case "angle": transform.rotationDegrees = 45
        case "magnification": transform.magnification = 2
        case "near-orthogonal-mirror":
            transform.rotationDegrees = 1e-14
            transform.mirrorX = true
        case "overflow":
            // Both original values are exact 2^62 DBU; adding the frame maximum must overflow Int64.
            let source = Double(Int64(1) << 62) / 1000
            properties["lef.macro.widthMicrometers"] = String(source)
            transform.translation.x = source
        default: Issue.record("Unknown source-frame scenario: \(scenario)")
        }
        let document = sourceDocument(properties: properties, transform: transform)
        if scenario == "angle" || scenario == "magnification" || scenario == "near-orthogonal-mirror" {
            #expect(throws: DEFIRConverterError.unrepresentableTransform) { _ = try build(document) }
        } else {
            do {
                _ = try build(document)
                Issue.record("Nonrepresentable source frame produced a snapshot: \(scenario)")
            } catch let error as ElectricalStandardLayoutImportError {
                guard case .malformedGeometry(let message) = error else {
                    Issue.record("Wrong source-frame failure: \(error)")
                    return
                }
                #expect(message.contains(scenario == "overflow" ? "overflow" : "database-grid"))
            }
        }
    }

    @Test func rejectsNonLEFPathFrameWithoutApproximatingItsFootprint() throws {
        let document = sourceDocument(properties: [:], geometry: .path(.init(
            points: [.zero, .init(x: 1.8, y: 0)], width: 0.2, endCap: .extend)))
        #expect(throws: ElectricalStandardLayoutImportError.malformedGeometry(
            "cell frame without LEF SIZE requires rectangle or polygon source geometry; PATH is unsupported"
        )) { _ = try build(document) }
    }

    private static let lefSize = [
        "lef.macro.widthMicrometers": "1.8", "lef.macro.heightMicrometers": "8.9",
    ]

    private func sourceDocument(
        properties: [String: String] = ElectricalStandardCellFrameTests.lefSize,
        geometry: LayoutGeometry? = nil,
        transform: LayoutTransform = .init(translation: .init(x: 10.4, y: 10)),
        repetition: LayoutRepetition? = nil
    ) -> LayoutDocument {
        let layer = LayoutLayerID(name: "M1", purpose: "drawing")
        let net = LayoutNet(name: "N")
        let master = LayoutCell(name: "INV", shapes: geometry.map { [LayoutShape(layer: layer, geometry: $0)] } ?? [],
            properties: properties)
        let route = LayoutShape(layer: layer, netID: net.id, geometry: .path(.init(
            points: [.zero, .init(x: 1, y: 0)], width: 0.2, endCap: .extend)))
        let top = LayoutCell(name: "TOP", shapes: [route], instances: [
            LayoutInstance(cellID: master.id, name: "U1", transform: transform, repetition: repetition),
        ], nets: [net])
        return LayoutDocument(name: "source-frame", units: .init(scale: .nanometerGrid),
            cells: [top, master], topCellID: top.id)
    }

    private func build(_ document: LayoutDocument) throws -> PhysicalDesignSnapshot {
        try ElectricalStandardLayoutSnapshotBuilder().build(document: document,
            technology: .standard(), sourceFormat: "canonical-source-frame")
    }
}
