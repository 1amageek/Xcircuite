import Foundation
import CryptoKit
import CircuiteFoundation
import PEXCore
import PEXNative
import LayoutCore
import LayoutTech
import LayoutIO

struct NativePEXFlowFixture {
    let root: URL
    let request: PEXRunRequest
    let technology: TechnologyIR
    let calibrationURL: URL
    let calibrationBytes = Data("analytic-fixture".utf8)

    init(root: URL, meshLimit: Int = 100_000, sharedProfile: Bool = false) throws {
        self.root = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        calibrationURL = root.appending(path: "calibration.bin")
        try calibrationBytes.write(to: calibrationURL)
        let calibration = try ArtifactID(digest: ContentDigest(algorithm: .sha256, hexadecimalValue:
            SHA256.hash(data: calibrationBytes).map { String(format: "%02x", $0) }.joined()), byteCount: UInt64(calibrationBytes.count))
        let range = PEXDimensionRangeMeters(minimumMeters: 1e-12, maximumMeters: 1)
        let model = PEXElectricalModel(law: .analyticalRectilinearV1, coplanarScreening: nil, processName: "analytic", cornerID: "tt",
            temperatureKelvin: 298.15, voltageVolts: 1.8, parameters: [:], referenceNodeName: "0", calibrationArtifacts: [calibration],
            conductors: [.init(layerName: "M1", bottomHeightMeters: 0, thicknessMeters: 1e-6, resistivityOhmMeters: 2e-8,
                groundAreaFaradsPerSquareMeter: 1e-4, groundPerimeterFaradsPerMeter: 1e-10, widthRange: range, lengthRange: range)],
            vias: [], couplings: [.init(firstLayerName: "M1", secondLayerName: "M1", areaFaradsPerSquareMeter: 1e-5,
                sidewallFarads: 1e-16, gapRange: range)])
        technology = .init(processName: "analytic", stack: [.init(name: "M1", order: 0)], logicalToPhysicalLayerMap: [:],
            vias: [], defaultExtractionRules: .default, backendHints: [:], electricalModels: [model])
        let layer = LayoutLayerID(name: "M1", purpose: "drawing")
        let netID = UUID(uuidString: "00000000-0000-0000-0000-000000000123")!
        func rect(_ x: Double, _ width: Double) -> LayoutShape {
            .init(layer: layer, geometry: .rect(.init(origin: .init(x: x, y: 0), size: .init(width: width, height: 1))))
        }
        let cell = LayoutCell(name: "TOP", shapes: [rect(0, 1)])
        let document = LayoutDocument(name: "analytical", cells: [cell], topCellID: cell.id)
        let config = try NativePEXConfiguration(layoutTechnology: .standard(), layers: [.init(layerID: layer, electricalName: "M1", isConductive: true)],
            supplementalPins: ["A", "B"].map { name in
                .init(cellName: "TOP", pin: .init(name: name, position: .init(x: 0.5, y: 0.5),
                    size: .init(width: 1, height: 1), layer: layer, netID: netID))
            }, netBindings: [.init(selector: .supplemental(occurrenceIndex: 0, expectedCellName: "TOP", netID: netID),
                netName: NetName("SIGNAL"))],
            electrodeBindings: [
                .init(pinIndex: 0, terminal: .init(netName: NetName("SIGNAL"), nodeName: NodeName("A")),
                    faces: [.init(side: .minX, coordinate: 0, begin: 0, end: 2000)]),
                .init(pinIndex: 1, terminal: .init(netName: NetName("SIGNAL"), nodeName: NodeName("B")),
                    faces: [.init(side: .maxX, coordinate: 2000, begin: 0, end: 2000)])],
            expectedCoordinateUnits: LayoutUnits(scale: try .init(databaseUnitsPerMicrometer: 2000)),
            maximumCellSpanDatabaseUnits: 2000,
            calculationLimits: .init(maximumMeshCells: meshLimit))
        let layout = root.appending(path: "input.gds")
        try MaskDataFormatConverter(tech: config.layoutTechnology).exportDocument(document, to: layout, format: .gds)
        let configurationURL = root.appending(path: "configuration.json")
        try JSONEncoder().encode(config).write(to: configurationURL)
        let source = root.appending(path: "source.spice")
        try Data(".subckt TOP A B\n.ends TOP\n".utf8).write(to: source)
        let profile: PEXProcessProfileReference?
        if sharedProfile {
            let url = root.appending(path: "profile.json")
            try Data("{\"profileID\":\"native-flow-fixture\"}".utf8).write(to: url)
            profile = .init(profileID: "native-flow-fixture", primaryDeckPath: url.path,
                cornerDeckPaths: ["tt": url.path], requiredViewPaths: [
                    PEXProcessProfileReference.qualificationProfileViewRole: url.path,
                    "technologyLEF": url.path])
        } else { profile = nil }
        request = .init(layoutURL: layout, layoutFormat: .gds, sourceNetlistURL: source,
            sourceNetlistFormat: .spice, topCell: "TOP", corners: [.init(id: "tt")], technology: .inline(technology),
            nativeInput: try .init(configurationURL: configurationURL, calibrations: [.init(artifactID: calibration, url: calibrationURL)]),
            processProfile: profile, backendSelection: .init(backendID: "native"), options: .default, workingDirectory: root)
    }
}
