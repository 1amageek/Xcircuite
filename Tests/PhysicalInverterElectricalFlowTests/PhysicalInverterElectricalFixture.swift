import CircuiteFoundation
import DesignFlowKernel
import Foundation
import LayoutCore
import LayoutIO
import LayoutTech
import LayoutVerify
import PEXCore
import PEXNative
import PhysicalInverterCharacterizationSupport
import PhysicalInverterElectricalTestSupport
import PhysicalInverterTestSupport
import Testing
import Xcircuite

struct PhysicalInverterElectricalFixture: Sendable {
    enum Failure: Error { case invalidUnits, invalidCoordinate }

    static let portNames = ["in", "out", "vdd", "vss"]
    let root: URL
    let retainsOutput: Bool
    let master: PhysicalInverterMasterFixture
    let document: LayoutDocument
    let configuration: NativePEXConfiguration
    let law: SampleInverterElectricalLaw
    let calibrationID: ArtifactID
    let technology: TechnologyIR
    let nativeReference: PEXNativeInputReference

    static func write(name: String) throws -> Self {
        let retained = ProcessInfo.processInfo.environment["LSI_ELECTRICAL_FLOW_OUTPUT_ROOT"]
        let parent = retained.map { URL(filePath: $0, directoryHint: .isDirectory) }
            ?? FileManager.default.temporaryDirectory
        let root = parent.appending(path: "\(name)-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let master = try PhysicalInverterMasterFixture.write(to: root)
        let document = try MaskDataFormatConverter(tech: master.technology)
            .importDocument(from: root.appending(path: "master.gds"), format: .gds)
        guard document.units.scale.databaseUnitsPerMicrometer == 1000 else { throw Failure.invalidUnits }
        let configuration = try makeConfiguration(master: master, document: document)
        let law = SampleInverterElectricalLaw(masterDigests: master.contentDigests)
        let calibrationBytes = try PhysicalInverterCharacterizationFixture.encode(law)
        let calibrationID = try ArtifactID(digest: ContentDigest(algorithm: .sha256,
            hexadecimalValue: PhysicalInverterCharacterizationFixture.digest(calibrationBytes)),
            byteCount: UInt64(calibrationBytes.count))
        let calibrationURL = root.appending(path: "electrical-law-calibration.json")
        try calibrationBytes.write(to: calibrationURL, options: .atomic)
        let technology = try law.technology(calibration: calibrationID)
        let configurationURL = root.appending(path: "native-configuration.json")
        try PhysicalInverterCharacterizationFixture.encode(configuration).write(to: configurationURL, options: .atomic)
        let reference = try PEXNativeInputReference(configurationURL: configurationURL,
            calibrations: [.init(artifactID: calibrationID, url: calibrationURL)])
        try PhysicalInverterCharacterizationFixture.encode(reference)
            .write(to: root.appending(path: "native-reference.json"), options: .atomic)
        try PhysicalInverterCharacterizationFixture.encode(technology)
            .write(to: root.appending(path: "electrical-technology.json"), options: .atomic)
        return Self(root: root, retainsOutput: retained != nil, master: master, document: document,
            configuration: configuration, law: law, calibrationID: calibrationID,
            technology: technology, nativeReference: reference)
    }

    private static func makeConfiguration(master: PhysicalInverterMasterFixture, document: LayoutDocument)
        throws -> NativePEXConfiguration {
        let m1 = LayoutLayerID(name: "M1", purpose: "drawing")
        let nets = try portNames.indices.map { index in
            try #require(UUID(uuidString: "00000000-0000-0000-0000-00000000010\(index)"))
        }
        let boxes = try portNames.map { try #require(master.ports[$0]) }
        let pins: [NativePEXPinDefinition] = boxes.enumerated().map { index, box in
            .init(cellName: "INV", pin: .init(name: portNames[index], position: box.center,
                size: box.size, layer: m1, netID: nets[index]))
        }
        let captureLimits = NativePEXCaptureLimits()
        var annotated = document
        let rootIndex = try #require(annotated.cells.firstIndex { $0.name == "INV" })
        #expect(annotated.cells[rootIndex].pins.isEmpty)
        annotated.cells[rootIndex].pins.append(contentsOf: pins.map(\.pin))
        // The geometry owner refines integer coordinates for centered pin boundaries.
        // Source document units and micrometer-valued shapes are left unchanged.
        let capture = try DeviceExtractor().captureConductors(document: annotated, tech: master.technology,
            cellID: annotated.cells[rootIndex].id, limits: captureLimits.geometryLimits,
            electricalContext: .deviceAwareMOS)
        guard capture.hierarchy.units == document.units else { throw Failure.invalidUnits }
        let units = capture.coordinateUnits
        func exactCoordinate(_ micrometers: Double) throws -> Int32 {
            let value = try units.scale.databaseUnits(forMicrometers: micrometers)
            let restored = units.scale.micrometers(forDatabaseUnits: value)
            guard restored.isFinite, let integer = Int32(exactly: value),
                  abs(restored - micrometers) <= max(restored.ulp, micrometers.ulp) * 4 else {
                throw Failure.invalidCoordinate
            }
            return integer
        }
        let electrodes = try boxes.enumerated().map { index, box in
            let vertical = index >= 2
            return NativePEXElectrodeBinding(pinIndex: index,
                terminal: .init(netName: .init(portNames[index]), nodeName: .init(portNames[index])),
                faces: [.init(side: vertical ? .minX : .minY,
                    coordinate: try exactCoordinate(vertical ? box.minX : box.minY),
                    begin: try exactCoordinate(vertical ? box.minY : box.minX),
                    end: try exactCoordinate(vertical ? box.maxY : box.maxX))])
        }
        return try NativePEXConfiguration(version: 3, layoutTechnology: master.technology,
            layers: ["ACTIVE", "POLY", "CONTACT", "M1", "VIA1", "M2"].map { name in
                let cut = name == "CONTACT" || name == "VIA1"
                return .init(layerID: .init(name: name, purpose: cut ? "cut" : "drawing"),
                    electricalName: name, isConductive: !cut)
            }, supplementalPins: pins,
            netBindings: portNames.enumerated().map {
                .init(selector: .supplemental(occurrenceIndex: 0, expectedCellName: "INV", netID: nets[$0.offset]),
                    netName: .init($0.element))
            }, electrodeBindings: electrodes, expectedCoordinateUnits: units,
            maximumCellSpanDatabaseUnits: exactCoordinate(0.2), captureLimits: captureLimits,
            electricalContext: .deviceAwareMOS)
    }

    func makeStore() async throws -> XcircuiteWorkspaceStore {
        let store = try XcircuiteWorkspaceStore(projectRoot: root)
        try await store.createWorkspace()
        return store
    }

    func pexExecutor(store: XcircuiteWorkspaceStore, timingCorner: PEXCornerID? = nil) async throws -> PEXFlowStageExecutor {
        func binding(_ path: String, _ id: String, _ kind: ArtifactKind,
            _ format: ArtifactFormat) async throws -> XcircuiteFlowInputReference {
            .artifact(try await store.makeArtifactBinding(forProjectRelativePath: path,
                logicalID: id, role: .input, kind: kind, format: format))
        }
        return try await PEXFlowStageExecutor.production(stageID: "pex.extract",
            layoutInput: binding("master.gds", "original-master-gds", .layout, .gdsii), layoutFormat: .gds,
            sourceNetlistInput: binding("master.spice", "original-master-spice", .netlist, .spice),
            topCell: "INV", corners: [law.corner],
            technology: .input(binding("electrical-technology.json", "sample-electrical-technology", .technology, .json)),
            nativeInput: .init(referenceInput: binding("native-reference.json", "native-reference", .other, .json),
                configurationInput: binding("native-configuration.json", "native-configuration",
                    ArtifactKind(rawValue: PEXArtifactKind.nativeConfigurationInput.foundationRawValue), .json)),
            backendSelection: .init(backendID: "native"), options: .default, staSPEFCornerID: timingCorner ?? law.cornerID)
    }

    func preparedInput() throws -> NativePEXPreparedInput {
        try LayoutPEXInputPreparer().prepare(document: document, topCell: "INV", configuration: configuration)
    }

    func verifyOriginals() throws {
        for (path, digest) in master.contentDigests {
            #expect(PhysicalInverterCharacterizationFixture.digest(try Data(contentsOf: root.appending(path: path))) == digest,
                "Original master changed: \(path)")
        }
    }

    func cleanup() {
        if retainsOutput { return }
        do { try FileManager.default.removeItem(at: root) }
        catch { Issue.record("Electrical fixture cleanup failed: \(error)") }
    }
}
