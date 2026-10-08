import Foundation
import DEF
import LayoutIR
import LayoutCore
import LayoutTech
import LayoutVerify
import PhysicalDesignCore

public struct ElectricalStandardLayoutSnapshotBuilder: Sendable {
    private struct NetContext: Sendable {
        var nameByID: [UUID: String]
        var idByName: [String: UUID]
    }

    public init() {}

    public func build(
        document: LayoutDocument,
        technology: LayoutTechDatabase,
        topCellName: String? = nil,
        sourceFormat: String,
        connectivityDocument: LayoutDocument? = nil,
        connectivitySourceFormat: String? = nil,
        captureLimits: LayoutConductorCaptureLimits = .default
    ) throws -> PhysicalDesignSnapshot {
        let geometryCell = try resolveTopCell(document, requestedName: topCellName)
        let electricalCell = try resolveTopCell(
            connectivityDocument ?? document,
            requestedName: topCellName
        )
        guard geometryCell.name == electricalCell.name else {
            throw ElectricalStandardLayoutImportError.malformedGeometry(
                "geometry top cell \(geometryCell.name) does not match connectivity top cell \(electricalCell.name)"
            )
        }

        let dbuPerMicron = document.units.scale.databaseUnitsPerMicrometer
        guard dbuPerMicron.isFinite, dbuPerMicron > 0 else {
            throw ElectricalStandardLayoutImportError.malformedGeometry("DBU per micron must be positive")
        }
        guard let unitsPerMicron = Int(exactly: dbuPerMicron),
              Double(exactly: unitsPerMicron) != nil else {
            throw ElectricalStandardLayoutImportError.malformedGeometry("DBU per micron must be an exactly representable integer")
        }
        if let connectivityDocument,
           connectivityDocument.units.scale.databaseUnitsPerMicrometer != dbuPerMicron {
            throw ElectricalStandardLayoutImportError.malformedGeometry("geometry and connectivity database scales differ")
        }
        let netContext = makeNetContext(electricalCell)
        let routes = try makeRoutes(
            topCell: electricalCell,
            netContext: netContext,
            technology: technology,
            scale: dbuPerMicron, sourceFormat: connectivitySourceFormat ?? sourceFormat
        )
        let admitted = try makePins(document: connectivityDocument ?? document, topCell: electricalCell,
            netContext: netContext, routes: routes, technology: technology, scale: dbuPerMicron,
            limits: captureLimits)
        let pins = admitted.pins
        let nets = try makeNets(topCell: electricalCell, pins: pins, netContext: netContext,
            sourceFormat: connectivitySourceFormat ?? sourceFormat)
        let vias = try makeVias(
            topCell: electricalCell,
            netContext: netContext,
            technology: technology,
            scale: dbuPerMicron
        )
        guard !nets.isEmpty, !routes.isEmpty else {
            throw ElectricalStandardLayoutImportError.missingElectricalConnectivity
        }

        let cells = try makeCells(document: connectivityDocument ?? document, topCell: electricalCell, scale: dbuPerMicron)
        let bounds = boundingBox(
            geometryCell: geometryCell,
            electricalCell: electricalCell,
            scale: dbuPerMicron
        )
        let powerStructures = makePowerStructures(
            topCell: electricalCell,
            netContext: netContext,
            technology: technology,
            scale: dbuPerMicron
        )
        return PhysicalDesignSnapshot(
            topCell: geometryCell.name,
            unitsPerMicron: unitsPerMicron,
            die: bounds,
            core: bounds,
            cells: cells,
            pins: pins,
            nets: nets,
            powerStructures: powerStructures,
            routes: routes,
            vias: vias,
            metadata: [
                "sourceFormat": sourceFormat,
                "sourceTopCell": geometryCell.name,
                "sourceUnitsPerMicron": String(unitsPerMicron),
                "standardFormatSemantics": "layout-geometry-and-routed-connectivity",
                "connectivitySourceFormat": connectivitySourceFormat ?? sourceFormat,
                "sourcePinAccess": String(decoding: try JSONEncoder().encode(admitted.access), as: UTF8.self),
            ]
        )
    }

    private func resolveTopCell(
        _ document: LayoutDocument,
        requestedName: String?
    ) throws -> LayoutCell {
        if let requestedName {
            let matches = document.cells.filter { $0.name == requestedName }
            guard matches.count == 1, let namedCell = matches.first else {
                throw ElectricalStandardLayoutImportError.invalidTopCell
            }
            return namedCell
        }
        if let topCellID = document.topCellID,
           let identifiedCell = document.cell(withID: topCellID) {
            return identifiedCell
        }
        if let firstCell = document.cells.first {
            return firstCell
        }
        throw ElectricalStandardLayoutImportError.invalidTopCell
    }

    private func makeNetContext(_ topCell: LayoutCell) -> NetContext {
        let nameByID = Dictionary(uniqueKeysWithValues: topCell.nets.map { ($0.id, $0.name) })
        let idByName = Dictionary(uniqueKeysWithValues: topCell.nets.map { ($0.name, $0.id) })
        return NetContext(nameByID: nameByID, idByName: idByName)
    }

    private struct EndpointKey: Hashable {
        let net: String
        let layer: Int
        let x: Int64
        let y: Int64
    }

    private struct WireEndpoint {
        let key: EndpointKey
        let routeID: String
        let segmentID: String
        let ordinal: Int
    }

    private struct CapturedPinPort: Codable {
        let minX: Int64
        let minY: Int64
        let maxX: Int64
        let maxY: Int64
        let unitsPerMicron: Int64
    }

    private struct PinAccess: Codable {
        let pinID: String
        let cellID: String?
        let master: String
        let pin: String
        let net: String
        let port: LayoutRect
        let capturedPort: CapturedPinPort
        let pose: [LayoutTransform]
        let sourceWireID: String
        let sourceSegmentID: String
        let sourceEndpointOrdinal: Int
        let wireLayer: Int
        let portLayer: Int
        let contactedViaIDs: [String]
        let contactedViaMasters: [String]
    }

    private func makePins(
        document: LayoutDocument, topCell: LayoutCell, netContext: NetContext,
        routes: [PhysicalDesignSnapshot.Route], technology: LayoutTechDatabase,
        scale: Double, limits: LayoutConductorCaptureLimits
    ) throws -> (pins: [PhysicalDesignSnapshot.Pin], access: [PinAccess]) {
        guard !topCell.pins.isEmpty || !topCell.instances.isEmpty else { return ([], []) }
        let routeLayers = Set(routes.flatMap(\.segments).map(\.layer))
        let layers = Set(technology.layers.filter { routeLayers.contains($0.gdsLayer) }.map(\.id))
            .union(document.cells.flatMap(\.pins).map(\.layer))
        let capture: LayoutConductorSnapshot
        do {
            capture = try LayoutConnectivityExtractor().captureConductors(document: document,
                tech: technology, conductiveLayers: layers, cellID: topCell.id, limits: limits)
        } catch LayoutConductorCaptureError.cancelled {
            throw CancellationError()
        }
        guard let sourceUnits = Int64(exactly: scale), sourceUnits > 0,
              let captureUnits = Int64(exactly: capture.coordinateUnits.scale.databaseUnitsPerMicrometer),
              captureUnits > 0, captureUnits % sourceUnits == 0 else {
            throw ElectricalStandardLayoutImportError.malformedGeometry("pin capture scales require positive integer DBU and an exact integer multiple")
        }
        let endpointMultiplier = captureUnits / sourceUnits
        guard endpointMultiplier > 0 else {
            throw ElectricalStandardLayoutImportError.malformedGeometry("pin capture scale must not coarsen source endpoint coordinates")
        }
        var degree: [EndpointKey: Int] = [:]
        var endpoints: [WireEndpoint] = []
        let sourceWireIDs = Set(topCell.shapes.compactMap { shape -> String? in
            guard case let .path(path) = shape.geometry, path.points.count == 2,
                  shape.properties["def.pin.name"] == nil else { return nil }
            return shape.id.uuidString
        })
        for route in routes where sourceWireIDs.contains(route.id) {
            for segment in route.segments {
                for (ordinal, point) in [(0, (segment.x1, segment.y1)), (1, (segment.x2, segment.y2))] {
                    let key = EndpointKey(net: route.netID, layer: segment.layer, x: point.0, y: point.1)
                    degree[key, default: 0] += 1
                    endpoints.append(.init(key: key, routeID: route.id, segmentID: segment.id, ordinal: ordinal))
                }
            }
        }
        let terminalsByNet = Dictionary(grouping: endpoints.filter { degree[$0.key] == 1 }, by: { $0.key.net })
        var remainingProbes = limits.maximumContactProbes
        var pins: [PhysicalDesignSnapshot.Pin] = []
        var records: [PinAccess] = []
        for capturedPin in capture.pins {
            if Task.isCancelled { throw CancellationError() }
            let sourcePin = capture.hierarchy.pins[capturedPin.sourcePinIndex]
            let occurrence = capture.hierarchy.occurrences[capturedPin.occurrenceIndex]
            let cellID: String?
            let master: String
            if capturedPin.occurrenceIndex == 0 {
                guard sourcePin.netID != nil else { continue }
                cellID = nil
                master = topCell.name
            } else {
                guard occurrence.terminalNetIDs[sourcePin.name] != nil else { continue }
                // FIXME(INCOMPLETE_IMPLEMENTATION): Production standard electrical preparation
                // supports direct single occurrences only. Nested/array instance identities
                // require an exact gate-design occurrence mapping before successful signoff.
                guard occurrence.path.count == 1, let step = occurrence.path.first,
                      step.row == 0, step.column == 0,
                      let instance = topCell.instances.first(where: { $0.id == step.instanceID }),
                      instance.occurrenceTransforms().count == 1,
                      let sourceMaster = document.cell(withID: occurrence.sourceCellID) else {
                    throw ElectricalStandardLayoutImportError.pinAccessUnavailable("nested or array terminal \(sourcePin.name)")
                }
                cellID = instance.name
                master = sourceMaster.name
            }
            guard let declared = capturedPin.declaredNet, declared.occurrenceIndex == 0,
                  let net = netContext.nameByID[declared.netID],
                  let direction = sourcePin.direction,
                  let portLayer = technology.layerDefinition(for: sourcePin.layer)?.gdsLayer,
                  capturedPin.bands.count == 1, let band = capturedPin.bands.first,
                  band.minX < band.maxX, band.minY < band.maxY else {
                throw ElectricalStandardLayoutImportError.pinAccessUnavailable("missing source net, direction or rectangular port for \(cellID ?? "top"):\(sourcePin.name)")
            }
            let capturedPort = CapturedPinPort(minX: Int64(band.minX), minY: Int64(band.minY),
                maxX: Int64(band.maxX), maxY: Int64(band.maxY), unitsPerMicron: captureUnits)
            // Display geometry is derived from admitted integer bounds; endpoint
            // membership and retained exact evidence use the captured lattice.
            let displayScale = Double(captureUnits)
            let port = LayoutRect(origin: .init(x: Double(capturedPort.minX) / displayScale,
                                                y: Double(capturedPort.minY) / displayScale),
                size: .init(width: Double(capturedPort.maxX - capturedPort.minX) / displayScale,
                            height: Double(capturedPort.maxY - capturedPort.minY) / displayScale))
            guard capturedPin.componentIndices.count == 1,
                  let componentIndex = capturedPin.componentIndices.first,
                  !capture.shortComponentIndices.contains(componentIndex),
                  capture.components[componentIndex].declaredNets == [declared],
                  !capturedPin.footprintIndices.isEmpty else {
                throw ElectricalStandardLayoutImportError.pinAccessUnavailable("unconnected or conflicting port \(cellID ?? "top"):\(sourcePin.name)")
            }
            let component = capture.components[componentIndex]
            var wireIDs: Set<String> = []
            for index in component.footprintIndices {
                guard remainingProbes > 0 else {
                    throw ElectricalStandardLayoutImportError.pinAccessUnavailable("component contact probe budget exhausted")
                }
                remainingProbes -= 1
                let footprint = capture.footprints[index]
                if footprint.occurrenceIndex == 0, case .shape = footprint.source {
                    wireIDs.insert(footprint.sourceID.uuidString)
                }
            }
            var candidates: [WireEndpoint] = []
            for endpoint in terminalsByNet[net] ?? [] {
                guard remainingProbes > 0 else {
                    throw ElectricalStandardLayoutImportError.pinAccessUnavailable("terminal contact probe budget exhausted")
                }
                remainingProbes -= 1
                guard wireIDs.contains(endpoint.routeID) else { continue }
                let x = endpoint.key.x.multipliedReportingOverflow(by: endpointMultiplier)
                let y = endpoint.key.y.multipliedReportingOverflow(by: endpointMultiplier)
                guard !x.overflow, !y.overflow else {
                    throw ElectricalStandardLayoutImportError.malformedGeometry("pin access endpoint coordinate arithmetic overflows")
                }
                if x.partialValue >= capturedPort.minX, x.partialValue <= capturedPort.maxX,
                   y.partialValue >= capturedPort.minY, y.partialValue <= capturedPort.maxY {
                    candidates.append(endpoint)
                }
            }
            guard candidates.count == 1, let endpoint = candidates.first else {
                throw ElectricalStandardLayoutImportError.pinAccessUnavailable("expected one source terminal for \(cellID ?? "top"):\(sourcePin.name), found \(candidates.count)")
            }
            let id = "\(cellID ?? "top"):\(sourcePin.name):\(sourcePin.id.uuidString)"
            pins.append(.init(id: id, cellID: cellID, name: sourcePin.name,
                x: endpoint.key.x, y: endpoint.key.y, netID: net,
                direction: direction.rawValue, accessLayer: portLayer))
            let viaIndices = Set(capturedPin.footprintIndices.compactMap { index -> Int? in
                let footprint = capture.footprints[index]
                if case let .via(sourceIndex) = footprint.source { return sourceIndex }
                return nil
            })
            let vias = viaIndices.map { capture.hierarchy.vias[$0] }
            records.append(.init(pinID: id, cellID: cellID, master: master, pin: sourcePin.name,
                net: net, port: port, capturedPort: capturedPort, pose: occurrence.transforms, sourceWireID: endpoint.routeID,
                sourceSegmentID: endpoint.segmentID, sourceEndpointOrdinal: endpoint.ordinal,
                wireLayer: endpoint.key.layer, portLayer: portLayer,
                contactedViaIDs: Set(vias.map { $0.id.uuidString }).sorted(),
                contactedViaMasters: Set(vias.map(\.viaDefinitionID)).sorted()))
        }
        return (pins.sorted { $0.id < $1.id }, records.sorted { $0.pinID < $1.pinID })
    }

    private func makeNets(
        topCell: LayoutCell,
        pins: [PhysicalDesignSnapshot.Pin],
        netContext: NetContext,
        sourceFormat: String
    ) throws -> [PhysicalDesignSnapshot.Net] {
        var declarations: [String: (PhysicalDesignRouteClass, DEFSpecialNet.NetUse?)] = [:]
        if sourceFormat == "def" {
            for (prefix, routingClass) in [("def.net", PhysicalDesignRouteClass.regular),
                                           ("def.specialNet", PhysicalDesignRouteClass.special)] {
                guard let rawCount = topCell.properties["\(prefix).count"] else { continue }
                guard let count = Int(rawCount), count >= 0,
                      count <= topCell.nets.count else {
                    throw ElectricalStandardLayoutImportError.malformedGeometry("invalid DEF net metadata count")
                }
                for index in 0..<count {
                    let key = "\(prefix).\(index)"
                    guard let name = topCell.properties["\(key).name"],
                          netContext.idByName[name] != nil,
                          declarations[name] == nil else {
                        throw ElectricalStandardLayoutImportError.malformedGeometry("missing or conflicting DEF net declaration")
                    }
                    guard topCell.properties["\(key).source"] == nil,
                          topCell.properties["\(key).weight"] == nil else {
                        // FIXME(INCOMPLETE_IMPLEMENTATION): Electrical preparation does not retain
                        // DEF SOURCE or WEIGHT semantics. This production intake must refuse them
                        // until the canonical net and standard output contracts preserve them.
                        throw ElectricalStandardLayoutImportError.unsupportedRouteGeometry("DEF SOURCE or WEIGHT is not represented")
                    }
                    let use: DEFSpecialNet.NetUse?
                    if let rawUse = topCell.properties["\(key).use"] {
                        guard let parsed = DEFSpecialNet.NetUse(rawValue: rawUse) else {
                            throw ElectricalStandardLayoutImportError.malformedGeometry("invalid DEF net USE")
                        }
                        use = parsed
                    } else { use = nil }
                    declarations[name] = (routingClass, use)
                }
            }
            for shape in topCell.shapes {
                guard let kind = shape.properties["def.route.kind"] else { continue }
                guard let net = resolvedNetName(shape: shape, netContext: netContext),
                      let declaration = declarations[net],
                      (kind == "net" && declaration.0 == .regular)
                        || (kind == "specialNet" && declaration.0 == .special) else {
                    throw ElectricalStandardLayoutImportError.malformedGeometry("conflicting DEF route and net class")
                }
            }
        }
        return try topCell.nets.map { net in
            let pinIDs = pins.filter { $0.netID == net.name }.map(\.id)
            let declaration = declarations[net.name]
            if sourceFormat == "def", declaration == nil {
                throw ElectricalStandardLayoutImportError.malformedGeometry("missing DEF routing class for \(net.name)")
            }
            return PhysicalDesignSnapshot.Net(
                id: net.name,
                pinIDs: Array(Set(pinIDs)).sorted(),
                routingClass: declaration?.0, defUse: declaration?.1
            )
        }.sorted { $0.id < $1.id }
    }

    private func makeRoutes(
        topCell: LayoutCell,
        netContext: NetContext,
        technology: LayoutTechDatabase,
        scale: Double, sourceFormat: String
    ) throws -> [PhysicalDesignSnapshot.Route] {
        var routes: [PhysicalDesignSnapshot.Route] = []
        for shape in topCell.shapes {
            guard shape.properties["def.pin.name"] == nil else { continue }
            if sourceFormat == "def", shape.properties["def.route.kind"] == nil { continue }
            guard let netID = resolvedNetName(shape: shape, netContext: netContext),
                  let layer = technology.layerDefinition(for: shape.layer)?.gdsLayer else {
                continue
            }
            let segments = try routeSegments(
                shape: shape,
                layer: layer,
                scale: scale
            )
            guard !segments.isEmpty else {
                throw ElectricalStandardLayoutImportError.malformedGeometry(
                    "routed shape \(shape.id.uuidString) has no valid segment"
                )
            }
            routes.append(PhysicalDesignSnapshot.Route(
                id: shape.id.uuidString,
                netID: netID,
                segments: segments,
                defStatus: try routeStatus(shape, sourceFormat: sourceFormat),
                defShape: try routeShape(shape, sourceFormat: sourceFormat)
            ))
        }
        return routes.sorted { $0.id < $1.id }
    }

    private func routeStatus(_ shape: LayoutShape, sourceFormat: String) throws -> DEFRouteWire.RouteStatus? {
        guard sourceFormat == "def" else { return nil }
        guard let kind = shape.properties["def.route.kind"], kind == "net" || kind == "specialNet",
              let raw = shape.properties["def.route.status"],
              let status = DEFRouteWire.RouteStatus(rawValue: raw),
              status == .routed || status == .fixed || status == .cover else {
            // FIXME(INCOMPLETE_IMPLEMENTATION): This production projection does not retain
            // NEW, SHIELD or NOSHIELD statement grouping. Successful projection requires the
            // exact status and grouping to survive canonical state and standard export.
            throw ElectricalStandardLayoutImportError.unsupportedRouteGeometry("unrepresented DEF route status")
        }
        return status
    }

    private func routeShape(_ shape: LayoutShape, sourceFormat: String) throws -> DEFRouteSegment.RouteShape? {
        guard sourceFormat == "def", let raw = shape.properties["def.route.shape"] else { return nil }
        guard shape.properties["def.route.kind"] == "specialNet",
              let value = DEFRouteSegment.RouteShape(rawValue: raw) else {
            throw ElectricalStandardLayoutImportError.unsupportedRouteGeometry("invalid DEF special route SHAPE")
        }
        return value
    }

    private func routeSegments(
        shape: LayoutShape,
        layer: Int,
        scale: Double
    ) throws -> [PhysicalDesignSnapshot.RouteSegment] {
        let points: [(x: Int64, y: Int64)]
        let width: Int64
        let extensions: PhysicalDesignRouteEndpointExtensions
        switch shape.geometry {
        case let .path(path):
            guard path.points.count == 2 else {
                // FIXME(INCOMPLETE_IMPLEMENTATION): The production electrical layout importer
                // only admits independent straight conductors. Multi-segment paths require
                // proving that canonical square-ended segments preserve every join footprint.
                throw ElectricalStandardLayoutImportError.unsupportedRouteGeometry("path requires one straight conductor")
            }
            width = try databaseValue(path.width, scale: scale, field: "path width")
            let sourceExtensions: (begin: Double, end: Double)
            do { sourceExtensions = try path.flatEndpointExtensions() }
            catch {
                throw ElectricalStandardLayoutImportError.unsupportedRouteGeometry("unsupported path endpoint geometry: \(error)")
            }
            extensions = .init(
                beginDBU: try databaseValue(sourceExtensions.begin, scale: scale, field: "path begin extension"),
                endDBU: try databaseValue(sourceExtensions.end, scale: scale, field: "path end extension"))
            points = try path.points.map {
                (try databaseValue($0.x, scale: scale, field: "path x"),
                 try databaseValue($0.y, scale: scale, field: "path y"))
            }
        case let .rect(rect):
            let x = try databaseValue(rect.origin.x, scale: scale, field: "rectangle x")
            let y = try databaseValue(rect.origin.y, scale: scale, field: "rectangle y")
            let w = try databaseValue(rect.size.width, scale: scale, field: "rectangle width")
            let h = try databaseValue(rect.size.height, scale: scale, field: "rectangle height")
            guard w > 0, h > 0, w != h else {
                throw ElectricalStandardLayoutImportError.unsupportedRouteGeometry("rectangle has no nondegenerate constant-width centerline")
            }
            width = min(w, h)
            let half = width / 2
            extensions = .init(beginDBU: half, endDBU: half)
            if w > h {
                points = [(try add(x, half), try add(y, half)),
                          (try add(x, w - half), try add(y, half))]
            } else {
                points = [(try add(x, half), try add(y, half)),
                          (try add(x, half), try add(y, h - half))]
            }
        case .polygon:
            // FIXME(INCOMPLETE_IMPLEMENTATION): The production electrical layout importer
            // cannot infer a constant-width centerline from an arbitrary polygon.
            // A supported implementation must prove an exact conductor decomposition.
            throw ElectricalStandardLayoutImportError.unsupportedRouteGeometry("arbitrary polygon is not a constant-width route")
        }
        guard width > 0, width.isMultiple(of: 2), points.count >= 2 else {
            throw ElectricalStandardLayoutImportError.malformedGeometry("route requires positive even DBU width and at least two points")
        }
        return try points.dropLast().enumerated().map { index, start in
            let end = points[index + 1]
            guard (start.x == end.x) != (start.y == end.y) else {
                throw ElectricalStandardLayoutImportError.unsupportedRouteGeometry("route must contain nondegenerate rectilinear segments")
            }
            let segment = PhysicalDesignSnapshot.RouteSegment(
                id: "\(shape.id.uuidString)-\(index)", layer: layer,
                x1: start.x, y1: start.y, x2: end.x, y2: end.y, widthDBU: width,
                endpointExtensions: extensions
            )
            do { _ = try segment.qualifiedFootprint() }
            catch { throw ElectricalStandardLayoutImportError.malformedGeometry("route footprint: \(error)") }
            return segment
        }
    }

    private func databaseValue(_ value: Double, scale: Double, field: String) throws -> Int64 {
        guard value.isFinite, let candidate = Int64(exactly: (value * scale).rounded()),
              let exact = Double(exactly: candidate), exact / scale == value else {
            throw ElectricalStandardLayoutImportError.malformedGeometry("\(field) is not a representable integer database-grid value")
        }
        return candidate
    }

    private func add(_ a: Int64, _ b: Int64) throws -> Int64 {
        let (value, overflow) = a.addingReportingOverflow(b)
        guard !overflow else { throw ElectricalStandardLayoutImportError.malformedGeometry("route coordinate arithmetic overflows") }
        return value
    }

    private func makeVias(
        topCell: LayoutCell,
        netContext: NetContext,
        technology: LayoutTechDatabase,
        scale: Double
    ) throws -> [PhysicalDesignSnapshot.Via] {
        try topCell.vias.compactMap { via in
            guard let netID = via.netID.flatMap({ netContext.nameByID[$0] }),
                  let definition = technology.viaDefinition(for: via.viaDefinitionID),
                  let lowerLayer = technology.layerDefinition(for: definition.bottomLayer)?.gdsLayer,
                  let upperLayer = technology.layerDefinition(for: definition.topLayer)?.gdsLayer else {
                return nil
            }
            guard via.geometryTransforms.isEmpty else {
                // FIXME(INCOMPLETE_IMPLEMENTATION): The production electrical layout importer
                // cannot represent transformed fixed-contact footprints in canonical Via.
                // Success requires preserving every transformed metal and cut region.
                throw ElectricalStandardLayoutImportError.unsupportedRouteGeometry("transformed fixed contact is not representable")
            }
            return PhysicalDesignSnapshot.Via(
                id: via.id.uuidString, netID: netID,
                x: try databaseValue(via.position.x, scale: scale, field: "via x"),
                y: try databaseValue(via.position.y, scale: scale, field: "via y"),
                lowerLayer: lowerLayer, upperLayer: upperLayer, master: definition.id
            )
        }.sorted { $0.id < $1.id }
    }

    private struct CellFramePoint {
        let x: Int64
        let y: Int64
    }

    private struct CellFrameBounds {
        let minX: Int64
        let minY: Int64
        let maxX: Int64
        let maxY: Int64

        var corners: [CellFramePoint] {
            [.init(x: minX, y: minY), .init(x: maxX, y: minY),
             .init(x: maxX, y: maxY), .init(x: minX, y: maxY)]
        }

        func union(_ other: Self) -> Self {
            .init(minX: min(minX, other.minX), minY: min(minY, other.minY),
                  maxX: max(maxX, other.maxX), maxY: max(maxY, other.maxY))
        }
    }

    private func cellFrameBounds(_ points: [CellFramePoint]) throws -> CellFrameBounds {
        guard let first = points.first else {
            throw ElectricalStandardLayoutImportError.malformedGeometry("cell frame has no source coordinates")
        }
        return points.dropFirst().reduce(.init(minX: first.x, minY: first.y, maxX: first.x, maxY: first.y)) {
            $0.union(.init(minX: $1.x, minY: $1.y, maxX: $1.x, maxY: $1.y))
        }
    }

    private func cellFramePoint(_ point: LayoutPoint, scale: Double, field: String) throws -> CellFramePoint {
        .init(x: try databaseValue(point.x, scale: scale, field: "\(field) x"),
              y: try databaseValue(point.y, scale: scale, field: "\(field) y"))
    }

    private func cellFrameAdd(_ a: Int64, _ b: Int64) throws -> Int64 {
        let (value, overflow) = a.addingReportingOverflow(b)
        guard !overflow else {
            throw ElectricalStandardLayoutImportError.malformedGeometry("cell frame coordinate arithmetic overflows")
        }
        return value
    }

    private func cellFrameNegate(_ value: Int64) throws -> Int64 {
        let (negated, overflow) = Int64.zero.subtractingReportingOverflow(value)
        guard !overflow else {
            throw ElectricalStandardLayoutImportError.malformedGeometry("cell frame reflection overflows")
        }
        return negated
    }

    private func cellFrameMultiply(_ value: Int64, by index: Int) throws -> Int64 {
        guard let multiplier = Int64(exactly: index) else {
            throw ElectricalStandardLayoutImportError.malformedGeometry("cell frame occurrence index is not representable")
        }
        let (product, overflow) = value.multipliedReportingOverflow(by: multiplier)
        guard !overflow else {
            throw ElectricalStandardLayoutImportError.malformedGeometry("cell frame occurrence offset overflows")
        }
        return product
    }

    private func cellFrameSource(_ master: LayoutCell, scale: Double) throws -> CellFrameBounds {
        if master.properties["lef.macro.widthMicrometers"] != nil || master.properties["lef.macro.heightMicrometers"] != nil {
            guard let widthText = master.properties["lef.macro.widthMicrometers"],
                  let heightText = master.properties["lef.macro.heightMicrometers"],
                  let width = Double(widthText), let height = Double(heightText),
                  width.isFinite, height.isFinite, width > 0, height > 0 else {
                throw ElectricalStandardLayoutImportError.malformedGeometry("invalid source SIZE for \(master.name)")
            }
            return .init(minX: 0, minY: 0,
                         maxX: try databaseValue(width, scale: scale, field: "cell source width"),
                         maxY: try databaseValue(height, scale: scale, field: "cell source height"))
        }
        var frame: CellFrameBounds?
        for shape in master.shapes {
            let bounds: CellFrameBounds
            switch shape.geometry {
            case let .rect(rect):
                let origin = try cellFramePoint(rect.origin, scale: scale, field: "cell source rectangle origin")
                let width = try databaseValue(rect.size.width, scale: scale, field: "cell source rectangle width")
                let height = try databaseValue(rect.size.height, scale: scale, field: "cell source rectangle height")
                bounds = try cellFrameBounds([origin, .init(x: cellFrameAdd(origin.x, width),
                                                           y: cellFrameAdd(origin.y, height))])
            case let .polygon(polygon):
                bounds = try cellFrameBounds(polygon.points.map {
                    try cellFramePoint($0, scale: scale, field: "cell source polygon vertex")
                })
            case .path:
                throw ElectricalStandardLayoutImportError.malformedGeometry(
                    "cell frame without LEF SIZE requires rectangle or polygon source geometry; PATH is unsupported")
            }
            frame = frame.map { $0.union(bounds) } ?? bounds
        }
        guard let frame else {
            throw ElectricalStandardLayoutImportError.malformedGeometry("master \(master.name) has no source frame")
        }
        return frame
    }

    private func cellFrameOrient(_ point: CellFramePoint, orientation: DEFOrientation) throws -> CellFramePoint {
        switch orientation {
        case .n: return point
        case .s: return try .init(x: cellFrameNegate(point.x), y: cellFrameNegate(point.y))
        case .w: return try .init(x: cellFrameNegate(point.y), y: point.x)
        case .e: return try .init(x: point.y, y: cellFrameNegate(point.x))
        case .fn: return try .init(x: cellFrameNegate(point.x), y: point.y)
        case .fs: return try .init(x: point.x, y: cellFrameNegate(point.y))
        case .fw: return .init(x: point.y, y: point.x)
        case .fe: return try .init(x: cellFrameNegate(point.y), y: cellFrameNegate(point.x))
        }
    }

    private func makeCells(
        document: LayoutDocument, topCell: LayoutCell, scale: Double
    ) throws -> [PhysicalDesignSnapshot.Cell] {
        var cells: [PhysicalDesignSnapshot.Cell] = []
        for instance in topCell.instances {
            guard let master = document.cell(withID: instance.cellID) else {
                throw ElectricalStandardLayoutImportError.malformedGeometry("missing master for \(instance.name)")
            }
            let frame = try cellFrameSource(master, scale: scale)
            let transform = instance.transform
            let rotation = transform.rotationDegrees.truncatingRemainder(dividingBy: 360)
            _ = try DEFIRConverter.transformToOrientation(.init(
                magnification: transform.magnification, angle: rotation))
            let orientation = try DEFIRConverter.transformToOrientation(.init(
                mirrorX: transform.mirrorX != transform.mirrorY, magnification: transform.magnification,
                angle: rotation + (transform.mirrorX ? 180 : 0)))
            let origin = try cellFramePoint(transform.translation, scale: scale, field: "cell translation")
            let columns = instance.repetition?.columns ?? 1, rows = instance.repetition?.rows ?? 1
            let (count, countOverflow) = columns.multipliedReportingOverflow(by: rows)
            guard columns > 0, rows > 0, !countOverflow else {
                throw ElectricalStandardLayoutImportError.malformedGeometry("cell frame occurrence count is invalid or overflows")
            }
            let columnStep = try cellFramePoint(instance.repetition?.columnStep ?? .zero,
                                                scale: scale, field: "cell column step")
            let rowStep = try cellFramePoint(instance.repetition?.rowStep ?? .zero,
                                             scale: scale, field: "cell row step")
            let corners = try frame.corners.map { try cellFrameOrient($0, orientation: orientation) }
            for row in 0..<rows {
                for column in 0..<columns {
                    let x = try cellFrameAdd(cellFrameAdd(origin.x, cellFrameMultiply(columnStep.x, by: column)),
                                             cellFrameMultiply(rowStep.x, by: row))
                    let y = try cellFrameAdd(cellFrameAdd(origin.y, cellFrameMultiply(columnStep.y, by: column)),
                                             cellFrameMultiply(rowStep.y, by: row))
                    let bounds = try cellFrameBounds(corners.map {
                        try .init(x: cellFrameAdd($0.x, x), y: cellFrameAdd($0.y, y))
                    })
                    let (width, widthOverflow) = bounds.maxX.subtractingReportingOverflow(bounds.minX)
                    let (height, heightOverflow) = bounds.maxY.subtractingReportingOverflow(bounds.minY)
                    guard !widthOverflow, !heightOverflow, width > 0, height > 0 else {
                        throw ElectricalStandardLayoutImportError.malformedGeometry("cell frame extent is invalid or overflows")
                    }
                    let index = row * columns + column
                    cells.append(.init(id: count == 1 ? instance.name : "\(instance.name)#\(index)",
                        master: master.name, x: bounds.minX, y: bounds.minY, width: width, height: height,
                        placed: true, orientation: orientation))
                }
            }
        }
        return cells.sorted { $0.id < $1.id }
    }

    private func makePowerStructures(
        topCell: LayoutCell,
        netContext: NetContext,
        technology: LayoutTechDatabase,
        scale: Double
    ) -> [PhysicalDesignSnapshot.PowerStructure] {
        topCell.shapes.compactMap { shape in
            guard let netID = resolvedNetName(shape: shape, netContext: netContext),
                  isPowerNet(netID),
                  let layer = technology.layerDefinition(for: shape.layer)?.gdsLayer else {
                return nil
            }
            let box = LayoutGeometryAnalysis.boundingBox(for: shape.geometry)
            return PhysicalDesignSnapshot.PowerStructure(
                id: shape.id.uuidString,
                netID: netID,
                kind: isGroundNet(netID) ? "ground-structure" : "power-structure",
                layer: layer,
                geometry: PhysicalDesignSnapshot.Rect(
                    x: coordinate(box.minX, scale: scale),
                    y: coordinate(box.minY, scale: scale),
                    width: coordinate(box.size.width, scale: scale),
                    height: coordinate(box.size.height, scale: scale)
                )
            )
        }.sorted { $0.id < $1.id }
    }

    private func boundingBox(
        geometryCell: LayoutCell,
        electricalCell: LayoutCell,
        scale: Double
    ) -> PhysicalDesignSnapshot.Rect? {
        let boxes = geometryCell.shapes.map { LayoutGeometryAnalysis.boundingBox(for: $0.geometry) }
            + geometryCell.pins.map {
                LayoutRect(origin: $0.position, size: $0.size)
            }
            + electricalCell.shapes.map { LayoutGeometryAnalysis.boundingBox(for: $0.geometry) }
        guard let first = boxes.first else { return nil }
        let union = boxes.dropFirst().reduce(first) { $0.union($1) }
        return PhysicalDesignSnapshot.Rect(
            x: coordinate(union.minX, scale: scale),
            y: coordinate(union.minY, scale: scale),
            width: coordinate(union.size.width, scale: scale),
            height: coordinate(union.size.height, scale: scale)
        )
    }

    private func resolvedNetName(shape: LayoutShape, netContext: NetContext) -> String? {
        if let netID = shape.netID {
            return netContext.nameByID[netID]
        }
        if let routeName = shape.properties["def.route.netName"] {
            return netContext.idByName[routeName].flatMap { netContext.nameByID[$0] }
        }
        return nil
    }

    private func coordinate(_ value: Double, scale: Double) -> Int64 {
        Int64((value * scale).rounded())
    }

    private func isGroundNet(_ name: String) -> Bool {
        let value = name.lowercased()
        return value.contains("gnd") || value.contains("vss") || value.contains("ground")
    }

    private func isPowerNet(_ name: String) -> Bool {
        let value = name.lowercased()
        return isGroundNet(name) || value.contains("vdd") || value.contains("vcc") || value.contains("power")
    }
}
