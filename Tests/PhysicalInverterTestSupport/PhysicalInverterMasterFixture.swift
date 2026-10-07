import CryptoKit
import Foundation
import LayoutAutoGen
import LayoutCore
import LayoutIO
import LayoutTech

/// Generated sample-process baseline inputs shared by the physical feedback fixture.
package struct PhysicalInverterMasterFixture: Sendable {
    package let technology: LayoutTechDatabase
    package let document: LayoutDocument
    package let ports: [String: LayoutRect]
    package let size: LayoutSize
    package let contentDigests: [String: String]

    package static func exactSourceRectangle(for shape: LayoutShape) throws -> LayoutRect {
        let rectangle: LayoutRect
        switch shape.geometry {
        case .rect(let value):
            rectangle = value
        case .polygon(let polygon):
            var points = polygon.points
            if points.count > 1, points.first == points.last { points.removeLast() }
            guard points.count == 4, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
                  Set(points).count == 4 else { throw FixtureError.invalidSourceRectangle }
            var minX = points[0].x, maxX = points[0].x
            var minY = points[0].y, maxY = points[0].y
            for point in points.dropFirst() {
                minX = min(minX, point.x); maxX = max(maxX, point.x)
                minY = min(minY, point.y); maxY = max(maxY, point.y)
            }
            let corners: Set<LayoutPoint> = [
                .init(x: minX, y: minY), .init(x: maxX, y: minY),
                .init(x: maxX, y: maxY), .init(x: minX, y: maxY)
            ]
            guard Set(points) == corners, points.indices.allSatisfy({ index in
                let next = points[(index + 1) % points.count]
                return (points[index].x == next.x) != (points[index].y == next.y)
            }) else { throw FixtureError.invalidSourceRectangle }
            rectangle = .init(origin: .init(x: minX, y: minY),
                size: .init(width: maxX - minX, height: maxY - minY))
        case .path:
            throw FixtureError.invalidSourceRectangle
        }
        guard rectangle.minX.isFinite, rectangle.minY.isFinite,
              rectangle.maxX.isFinite, rectangle.maxY.isFinite,
              rectangle.size.width.isFinite, rectangle.size.height.isFinite,
              rectangle.size.width > 0, rectangle.size.height > 0 else {
            throw FixtureError.invalidSourceRectangle
        }
        return rectangle
    }

    package static func write(to root: URL) throws -> Self {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let tech = LayoutTechDatabase.sampleProcess()
        let n = try device("nmos", name: "M2", nets: ["drain": "out", "gate": "in", "source": "vss", "bulk": "vss"], tech: tech)
        let p = try device("pmos", name: "M1", nets: ["drain": "out", "gate": "in", "source": "vdd", "bulk": "vdd"], tech: tech)
        let placedP = translated(p, by: .init(x: 0, y: try bounds(n).maxY - bounds(p).minY + 2))
        let connections = [(n, "gate", placedP, "gate"), (n, "drain", placedP, "drain"),
                           (n, "source", n, "bulk"), (placedP, "source", placedP, "bulk")]
        let routes = try connections.flatMap { a, ap, b, bp in
            try bridge(try pin(ap, a).position, try pin(bp, b).position, tech: tech)
        }
        let body = LayoutCell(name: "INV", shapes: n.shapes + placedP.shapes + routes,
                              vias: n.vias + placedP.vias, labels: n.labels + placedP.labels)
        let box = try bounds(body)
        let delta = LayoutPoint(x: -box.minX, y: -box.minY)
        let master = translated(body, by: delta)
        // SIZE is a declared fixture placement frame; it contains the original body.
        let size = LayoutSize(width: ceil(box.size.width * 10) / 10,
                              height: ceil(box.size.height * 10) / 10)
        let selections = [("in", n, "gate"), ("out", n, "drain"),
                          ("vss", n, "source"), ("vdd", placedP, "source")]
        var ports: [String: LayoutRect] = [:]
        for (name, cell, pinName) in selections {
            let terminal = try pin(pinName, cell)
            let surfaces = cell.shapes.compactMap { shape -> LayoutRect? in
                guard shape.layer == terminal.layer, case let .rect(rect) = shape.geometry,
                      rect.center == terminal.position else { return nil }
                return rect
            }
            guard surfaces.count == 1, let surface = surfaces.first else {
                throw FixtureError.missingTerminalSurface(pinName)
            }
            ports[name] = LayoutRect(origin: surface.origin.translated(by: delta), size: surface.size)
        }
        let document = LayoutDocument(name: "INV", cells: [master], topCellID: master.id)
        try MaskDataFormatConverter(tech: tech).exportDocument(document, to: root.appending(path: "master.gds"), format: .gds)
        let lef = try libraryLEF(size: size, ports: ports)
        let spice = """
        .subckt INV in out vdd vss
        M1 out in vdd vdd pmos W=2u L=0.18u
        M2 out in vss vss nmos W=2u L=0.18u
        .ends INV
        """
        try Data(lef.utf8).write(to: root.appending(path: "cells.lef"), options: .atomic)
        try Data(spice.utf8).write(to: root.appending(path: "master.spice"), options: .atomic)
        try Data("module INV(input in, input vdd, input vss, output out); assign out = ~in; endmodule\n".utf8)
            .write(to: root.appending(path: "master.v"), options: .atomic)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(tech).write(to: root.appending(path: "technology.json"), options: .atomic)
        let standardTechnology = IRTechLayoutConverter().exportTechLibrary(tech, name: "sample-process")
        try encoder.encode(standardTechnology).write(to: root.appending(path: "technology-ir.json"), options: .atomic)
        let files = ["master.gds", "cells.lef", "master.spice", "master.v", "technology.json", "technology-ir.json"]
        var digests: [String: String] = [:]
        for file in files {
            digests[file] = SHA256.hash(data: try Data(contentsOf: root.appending(path: file)))
                .map { String(format: "%02x", $0) }.joined()
        }
        return Self(technology: tech, document: document, ports: ports, size: size, contentDigests: digests)
    }

    private static func libraryLEF(size: LayoutSize, ports: [String: LayoutRect]) throws -> String {
        var text = "VERSION 5.8 ;\nUNITS\n DATABASE MICRONS 1000 ;\nEND UNITS\nSITE core\n CLASS CORE ;\n SIZE 0.1 BY \(size.height) ;\nEND core\nMACRO INV\n CLASS CORE ;\n ORIGIN 0 0 ;\n SIZE \(size.width) BY \(size.height) ;\n SITE core ;\n"
        for name in ports.keys.sorted() {
            guard let r = ports[name] else { throw FixtureError.missingPin(name) }
            let direction = name == "in" ? "INPUT" : name == "out" ? "OUTPUT" : "INOUT"
            let use = name == "vdd" ? "POWER" : name == "vss" ? "GROUND" : "SIGNAL"
            // Quantization matches the standard GDS writer's declared 1000 DBU grid.
            func micron(_ x: Double) -> Double { (x * 1000).rounded() / 1000 }
            text += " PIN \(name)\n DIRECTION \(direction) ;\n USE \(use) ;\n PORT\n LAYER M1 ;\n RECT \(micron(r.minX)) \(micron(r.minY)) \(micron(r.maxX)) \(micron(r.maxY)) ;\n END\n END \(name)\n"
        }
        return text + "END INV\nEND LIBRARY\n"
    }

    private static func device(_ kind: String, name: String, nets: [String: String], tech: LayoutTechDatabase) throws -> LayoutCell {
        var cell = try MOSFETCellGenerator().generateCell(deviceKindID: kind, instanceName: name,
            parameters: ["w": 2, "l": 0.18, "nf": 1], tech: tech)
        cell.labels = cell.pins.compactMap { pin in
            nets[pin.name].map { LayoutLabel(text: $0, position: pin.position, layer: pin.layer) }
        }
        return cell
    }

    private static func pin(_ name: String, _ cell: LayoutCell) throws -> LayoutPin {
        guard let pin = cell.pins.first(where: { $0.name == name }) else { throw FixtureError.missingPin(name) }
        return pin
    }

    private static func bounds(_ cell: LayoutCell) throws -> LayoutRect {
        guard let shape = cell.shapes.first else { throw FixtureError.emptyBody }
        return cell.shapes.dropFirst().reduce(LayoutGeometryAnalysis.boundingBox(for: shape.geometry)) {
            $0.union(LayoutGeometryAnalysis.boundingBox(for: $1.geometry))
        }
    }

    private static func translated(_ cell: LayoutCell, by delta: LayoutPoint) -> LayoutCell {
        var result = cell
        result.shapes = cell.shapes.map { var x = $0; x.geometry = x.geometry.translated(by: delta); return x }
        result.vias = cell.vias.map { var x = $0; x.position = x.position.translated(by: delta); return x }
        result.labels = cell.labels.map { var x = $0; x.position = x.position.translated(by: delta); return x }
        result.pins = cell.pins.map { var x = $0; x.position = x.position.translated(by: delta); return x }
        return result
    }

    private static func bridge(_ a: LayoutPoint, _ b: LayoutPoint, tech: LayoutTechDatabase) throws -> [LayoutShape] {
        let layer = LayoutLayerID(name: "M1", purpose: "drawing")
        guard let rules = tech.ruleSet(for: layer) else { throw FixtureError.missingBridgeRule }
        guard rules.minWidth.isFinite, rules.minWidth > 0, tech.grid.isFinite, tech.grid > 0 else {
            throw FixtureError.invalidBridgeRule
        }
        let scale = tech.units.scale
        let gridDBU = try scale.databaseUnits(forMicrometers: tech.grid)
        let restoredGrid = scale.micrometers(forDatabaseUnits: gridDBU)
        guard gridDBU > 0, abs(restoredGrid - tech.grid) <= max(restoredGrid.ulp, tech.grid.ulp) * 4 else {
            throw FixtureError.invalidBridgeRule
        }
        let minimumDBU = try scale.databaseUnits(forMicrometers: rules.minWidth, rounding: .up)
        let (widthQuantum, quantumOverflow) = gridDBU.multipliedReportingOverflow(by: 2)
        guard !quantumOverflow, minimumDBU > 0 else { throw FixtureError.invalidBridgeRule }
        let gridCount = minimumDBU / widthQuantum + (minimumDBU % widthQuantum == 0 ? 0 : 1)
        let (halfWidthDBU, widthOverflow) = gridCount.multipliedReportingOverflow(by: gridDBU)
        let (widthDBU, doubledWidthOverflow) = halfWidthDBU.multipliedReportingOverflow(by: 2)
        guard !widthOverflow, !doubledWidthOverflow, Int32(exactly: widthDBU) != nil else {
            throw FixtureError.invalidBridgeRule
        }
        let halfWidth = scale.micrometers(forDatabaseUnits: halfWidthDBU)
        let width = scale.micrometers(forDatabaseUnits: widthDBU)
        guard width >= rules.minWidth else { throw FixtureError.invalidBridgeRule }
        func admit(_ value: Double) throws {
            let coordinate = try scale.databaseUnits(forMicrometers: value)
            let restored = scale.micrometers(forDatabaseUnits: coordinate)
            guard Int32(exactly: coordinate) != nil, coordinate.isMultiple(of: gridDBU),
                  abs(restored - value) <= max(restored.ulp, value.ulp) * 4 else {
                throw FixtureError.invalidBridgeCoordinate
            }
        }
        for point in [a, b] {
            try admit(point.x)
            try admit(point.y)
        }
        let corner = LayoutPoint(x: a.x, y: b.y)
        return try [(a, corner), (corner, b)].map { a, b in
            let rectangle = LayoutRect(
                origin: .init(x: min(a.x, b.x) - halfWidth, y: min(a.y, b.y) - halfWidth),
                size: .init(width: abs(a.x - b.x) + width, height: abs(a.y - b.y) + width))
            for value in [rectangle.minX, rectangle.minY, rectangle.maxX, rectangle.maxY] { try admit(value) }
            return LayoutShape(layer: layer, geometry: .rect(rectangle))
        }
    }

    private enum FixtureError: Error {
        case missingPin(String), missingTerminalSurface(String), emptyBody
        case missingBridgeRule, invalidBridgeRule, invalidBridgeCoordinate
        case invalidSourceRectangle
    }
}
