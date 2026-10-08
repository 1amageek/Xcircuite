import DEF
import Foundation
import LayoutCore
import LayoutIO
import LayoutTech
import LayoutVerify
import LEF
import PhysicalDesignCore
import Testing
import Xcircuite

@Suite("Exact captured electrical pin grid", .timeLimit(.minutes(1)))
struct ElectricalStandardPinGridTests {
    @Test func canonicalFNBoundaryRetainsOriginalEndpoint() throws {
        let layer = LayoutLayerID(name: "M1", purpose: "drawing")
        let net = LayoutNet(name: "N"), localNet = LayoutNet(name: "LOCAL")
        let pin = LayoutPin(name: "A", position: .init(x: 0.6, y: 2.2),
            size: .init(width: 0.4, height: 0.4), layer: layer, netID: localNet.id, direction: .input)
        let master = LayoutCell(name: "INV", pins: [pin], nets: [localNet], properties: [
            "lef.macro.widthMicrometers": "1.8", "lef.macro.heightMicrometers": "8.9",
        ])
        let route = LayoutShape(layer: layer, netID: net.id, geometry: .path(.init(
            points: [.init(x: 11.8, y: 12.2), .init(x: 12.8, y: 12.2)], width: 0.2, endCap: .extend)))
        let top = LayoutCell(name: "TOP", shapes: [route], instances: [
            LayoutInstance(cellID: master.id, name: "U1", transform: .init(
                translation: .init(x: 12.2, y: 10), mirrorX: true), terminalNetIDs: ["A": net.id]),
        ], nets: [net])
        let document = LayoutDocument(name: "canonical-pin-grid", units: .init(scale: .nanometerGrid),
            cells: [top, master], topCellID: top.id)
        try verify(document, orientation: .fn, expected: expected(.fn), sourceFormat: "canonical-pin-grid")
    }

    @Test(arguments: [DEFOrientation.n, .s, .w, .e, .fn, .fs, .fw, .fe])
    func actualDEFSourcePreservesBoundaryAccess(orientation: DEFOrientation) throws {
        let expected = expected(orientation)
        let library = try LEFLibraryReader.read(Data(Self.cellLEF.utf8))
        let source = Data("""
        VERSION 5.8 ; DESIGN TOP ; UNITS DISTANCE MICRONS 1000 ;
        DIEAREA ( 0 0 ) ( 30000 30000 ) ;
        COMPONENTS 1 ; - U1 INV + FIXED ( 10400 10000 ) \(orientation.rawValue) ; END COMPONENTS
        SPECIALNETS 1 ; - N ( U1 A ) + ROUTED M1 200
          ( \(expected.maxX) \(expected.endpointY) 100 ) ( \(expected.maxX + 1000) \(expected.endpointY) 100 ) ;
        END SPECIALNETS END DESIGN
        """.utf8)
        let document = try MaskDataFormatConverter(tech: .standard(), standardCellLibrary: library)
            .importFromData(source, format: .def)
        try verify(document, orientation: orientation, expected: expected, sourceFormat: "def")
    }

    private func verify(_ document: LayoutDocument, orientation: DEFOrientation,
        expected: Expected, sourceFormat: String) throws {
        let technology = LayoutTechDatabase.standard()
        let top = try #require(document.topCellID.flatMap { document.cell(withID: $0) })
        let instance = try #require(top.instances.first)
        let master = try #require(document.cell(withID: instance.cellID))
        let sourcePin = try #require(master.pins.first)
        let sourceRoute = try #require(top.shapes.first {
            if case .path = $0.geometry { return true }; return false
        })
        let sourceNet = try #require(top.nets.first { $0.name == "N" })
        let capture = try LayoutConnectivityExtractor().captureConductors(document: document, tech: technology,
            conductiveLayers: [sourcePin.layer], cellID: top.id)
        let capturedPin = try #require(capture.pins.first {
            capture.hierarchy.pins[$0.sourcePinIndex].id == sourcePin.id
        })
        #expect(capture.pins.count == 1 && capturedPin.bands.count == 1)
        #expect(capturedPin.occurrenceIndex == 1)
        #expect(capture.hierarchy.occurrences[capturedPin.occurrenceIndex].sourceCellID == master.id)
        let declared = LayoutConductorSnapshot.NetReference(occurrenceIndex: 0, netID: sourceNet.id)
        #expect(capturedPin.declaredNet == declared)
        #expect(capturedPin.componentIndices.count == 1 && !capturedPin.footprintIndices.isEmpty)
        #expect(capture.shortComponentIndices.isEmpty && capture.opens.isEmpty)
        let component = capture.components[try #require(capturedPin.componentIndices.first)]
        #expect(component.declaredNets == [declared])
        #expect(component.footprintIndices.contains {
            capture.footprints[$0].occurrenceIndex == 0 && capture.footprints[$0].sourceID == sourceRoute.id
        })
        let band = try #require(capturedPin.bands.first)
        let capturedScale = try #require(Int64(exactly: capture.coordinateUnits.scale.databaseUnitsPerMicrometer))
        let sourceScale = try #require(Int64(exactly: document.units.scale.databaseUnitsPerMicrometer))
        #expect(sourceScale == 1000)
        func sourceCoordinate(_ value: Int32) throws -> Int64 {
            let (product, overflow) = Int64(value).multipliedReportingOverflow(by: sourceScale)
            try #require(!overflow && capturedScale > 0 && product % capturedScale == 0)
            return product / capturedScale
        }
        #expect(try sourceCoordinate(band.minX) == expected.minX)
        #expect(try sourceCoordinate(band.maxX) == expected.maxX)
        #expect(try sourceCoordinate(band.minY) == expected.minY)
        #expect(try sourceCoordinate(band.maxY) == expected.maxY)

        let snapshot = try ElectricalStandardLayoutSnapshotBuilder().build(document: document,
            technology: technology, sourceFormat: sourceFormat)
        let pin = try #require(snapshot.pins.first)
        #expect(snapshot.pins.count == 1 && snapshot.routes.count == 1 && snapshot.cells.count == 1)
        #expect(snapshot.unitsPerMicron == 1000)
        #expect(pin.cellID == "U1" && pin.name == "A" && pin.netID == "N" && pin.direction == "input")
        #expect(pin.id == "U1:A:\(sourcePin.id.uuidString)")
        #expect(pin.x == expected.maxX && pin.y == expected.endpointY && pin.accessLayer == 1)
        let cell = try #require(snapshot.cells.first)
        #expect(cell.id == "U1" && cell.master == "INV" && cell.orientation == orientation && cell.placed)
        #expect(cell.x == 10400 && cell.y == 10000 && cell.width == expected.cellWidth && cell.height == expected.cellHeight)
        let route = try #require(snapshot.routes.first)
        let segment = try #require(route.segments.first)
        #expect(route.id == sourceRoute.id.uuidString && route.netID == "N" && route.segments.count == 1)
        #expect(segment.x1 == expected.maxX && segment.y1 == expected.endpointY)
        #expect(segment.x2 == expected.maxX + 1000 && segment.y2 == expected.endpointY)
        #expect(segment.layer == 1 && segment.widthDBU == 200)
        #expect(snapshot.nets.first { $0.id == "N" }?.pinIDs == [pin.id])
        let records = try JSONDecoder().decode([AccessRecord].self,
            from: Data(try #require(snapshot.metadata["sourcePinAccess"]).utf8))
        let access = try #require(records.first)
        #expect(records.count == 1)
        #expect(access.pinID == pin.id && access.cellID == "U1" && access.master == "INV" && access.pin == "A" && access.net == "N")
        #expect(access.sourceWireID == route.id && access.sourceSegmentID == segment.id && access.sourceEndpointOrdinal == 0)
        #expect(access.wireLayer == 1 && access.portLayer == 1)
        #expect(access.capturedPort.minX == Int64(band.minX) && access.capturedPort.maxX == Int64(band.maxX))
        #expect(access.capturedPort.minY == Int64(band.minY) && access.capturedPort.maxY == Int64(band.maxY))
        #expect(access.capturedPort.unitsPerMicron == capturedScale)
    }

    private struct Expected {
        let minX: Int64, maxX: Int64, minY: Int64, maxY: Int64, endpointY: Int64
        let cellWidth: Int64, cellHeight: Int64
    }

    private func expected(_ orientation: DEFOrientation) -> Expected {
        // Independent integer images of source RECT [400,800] x [2000,2400]
        // inside SIZE [0,1800] x [0,8900], placed at source (10400,10000).
        switch orientation {
        case .n: return .init(minX: 10800, maxX: 11200, minY: 12000, maxY: 12400, endpointY: 12200, cellWidth: 1800, cellHeight: 8900)
        case .s: return .init(minX: 11400, maxX: 11800, minY: 16500, maxY: 16900, endpointY: 16700, cellWidth: 1800, cellHeight: 8900)
        case .w: return .init(minX: 16900, maxX: 17300, minY: 10400, maxY: 10800, endpointY: 10600, cellWidth: 8900, cellHeight: 1800)
        case .e: return .init(minX: 12400, maxX: 12800, minY: 11000, maxY: 11400, endpointY: 11200, cellWidth: 8900, cellHeight: 1800)
        case .fn: return .init(minX: 11400, maxX: 11800, minY: 12000, maxY: 12400, endpointY: 12200, cellWidth: 1800, cellHeight: 8900)
        case .fs: return .init(minX: 10800, maxX: 11200, minY: 16500, maxY: 16900, endpointY: 16700, cellWidth: 1800, cellHeight: 8900)
        case .fw: return .init(minX: 12400, maxX: 12800, minY: 10400, maxY: 10800, endpointY: 10600, cellWidth: 8900, cellHeight: 1800)
        case .fe: return .init(minX: 16900, maxX: 17300, minY: 11000, maxY: 11400, endpointY: 11200, cellWidth: 8900, cellHeight: 1800)
        }
    }

    private struct AccessRecord: Decodable {
        let pinID: String, cellID: String?, master: String, pin: String, net: String
        let sourceWireID: String, sourceSegmentID: String
        let sourceEndpointOrdinal: Int, wireLayer: Int, portLayer: Int
        let capturedPort: CapturedPort

        struct CapturedPort: Decodable {
            let minX: Int64, minY: Int64, maxX: Int64, maxY: Int64, unitsPerMicron: Int64
        }
    }

    private static let cellLEF = """
    VERSION 5.8 ;
    UNITS DATABASE MICRONS 1000 ; END UNITS
    MACRO INV
      CLASS CORE ; ORIGIN 0 0 ; SIZE 1.8 BY 8.9 ; SYMMETRY X Y R90 ;
      PIN A
        DIRECTION INPUT ; USE SIGNAL ;
        PORT LAYER M1 ; RECT 0.4 2.0 0.8 2.4 ; END
      END A
    END INV
    END LIBRARY
    """
}
