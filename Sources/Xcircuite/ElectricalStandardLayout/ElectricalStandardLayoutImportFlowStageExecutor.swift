import CircuiteFoundation
import DesignFlowKernel
import Foundation
import GDSII
import LayoutCore
import LayoutIO
import LayoutIR
import LayoutTech
import LEF
import PhysicalDesignCore
import TechIR

public struct ElectricalStandardLayoutImportFlowStageExecutor: FlowStageExecutor {
    public let stageID: String
    public let toolID: String
    public let layoutFormat: LayoutFileFormat
    public let technologyFormat: LayoutFileFormat
    public let connectivityFormat: LayoutFileFormat
    public let topCellName: String?
    private let layoutInput: XcircuiteFlowInputReference
    private let technologyInput: XcircuiteFlowInputReference?
    private let technologyLayerMappingInput: XcircuiteFlowInputReference?
    private let standardCellLibraryInput: XcircuiteFlowInputReference?
    private let standardCellLibraryMaskInput: XcircuiteFlowInputReference?
    private let derivedGDSByteLimit: UInt64?
    private let connectivityInput: XcircuiteFlowInputReference?
    private let injectedTechnology: LayoutTechDatabase?

    public init(
        stageID: String = "electrical-signoff.standard-layout-import",
        toolID: String = "native-electrical-standard-layout-import",
        layoutInput: XcircuiteFlowInputReference,
        layoutFormat: LayoutFileFormat,
        technologyInput: XcircuiteFlowInputReference? = nil,
        technologyFormat: LayoutFileFormat = .lef,
        technologyLayerMappingInput: XcircuiteFlowInputReference? = nil,
        standardCellLibraryInput: XcircuiteFlowInputReference? = nil,
        standardCellLibraryMaskInput: XcircuiteFlowInputReference? = nil,
        derivedGDSByteLimit: UInt64? = nil,
        connectivityInput: XcircuiteFlowInputReference? = nil,
        connectivityFormat: LayoutFileFormat = .def,
        topCellName: String? = nil,
        technology: LayoutTechDatabase? = nil
    ) {
        self.stageID = stageID
        self.toolID = toolID
        self.layoutFormat = layoutFormat
        self.technologyFormat = technologyFormat
        self.technologyLayerMappingInput = technologyLayerMappingInput
        self.connectivityFormat = connectivityFormat
        self.topCellName = topCellName
        self.layoutInput = layoutInput
        self.technologyInput = technologyInput
        self.standardCellLibraryInput = standardCellLibraryInput
        self.standardCellLibraryMaskInput = standardCellLibraryMaskInput
        self.derivedGDSByteLimit = derivedGDSByteLimit
        self.connectivityInput = connectivityInput
        self.injectedTechnology = technology
    }

    public func execute(
        stage: FlowStageDefinition,
        context: FlowExecutionContext
    ) async throws -> FlowStageResult {
        do {
            try await context.checkCancellation()
            try validate(stage: stage, context: context)
            let producer = try ProducerIdentity(
                kind: .engine,
                identifier: toolID,
                version: "1.0.0"
            )
            let layoutBinding = try await inputReference(layoutInput,
                artifactID: "electrical-standard-layout-input", kind: .layout,
                format: artifactFormat(for: layoutFormat), context: context)
            let layoutBytes = try await context.infrastructure.loadArtifactContent(for: layoutBinding)
            let loadedTechnology = try await loadTechnology(context: context)
            let technology = loadedTechnology.database
            var inputArtifacts = [layoutBinding] + loadedTechnology.bindings
            let library: LEFDocument?
            if let standardCellLibraryInput {
                guard layoutFormat == .def || connectivityInput != nil && connectivityFormat == .def else {
                    throw ElectricalStandardLayoutImportError.unsupportedLayoutFormat("unused standard cell LEF")
                }
                let binding = try await inputReference(standardCellLibraryInput,
                    artifactID: "electrical-standard-cell-library-input", kind: .technology,
                    format: .lef, context: context)
                library = try LEFLibraryReader.read(await context.infrastructure.loadArtifactContent(for: binding))
                inputArtifacts.append(binding)
            } else {
                library = nil
            }
            let mask: IRLibrary?
            if let standardCellLibraryMaskInput {
                guard library != nil, technologyInput != nil, injectedTechnology == nil,
                      layoutFormat == .def, connectivityInput == nil,
                      derivedGDSByteLimit != nil else {
                    throw ElectricalStandardLayoutImportError.unsupportedLayoutFormat(
                        "full master mask requires primary DEF, selected cell LEF, derivedGDSByteLimit and no connectivity input")
                }
                let binding = try await inputReference(standardCellLibraryMaskInput,
                    artifactID: "electrical-standard-cell-mask-input", kind: .layout,
                    format: .gdsii, context: context)
                guard binding.role == .input || binding.role == .output else {
                    throw ElectricalStandardLayoutImportError.malformedGeometry("master mask must have input or output purpose")
                }
                mask = try GDSLibraryReader.read(await context.infrastructure.loadArtifactContent(for: binding))
                inputArtifacts.append(binding)
            } else {
                mask = nil
            }
            let converter = MaskDataFormatConverter(tech: technology,
                standardCellLibrary: library, standardCellLibraryMask: mask)
            let document = try converter.importFromData(layoutBytes, format: layoutFormat)
            let connectivityDocument: LayoutDocument?
            if let connectivityInput {
                let binding = try await inputReference(connectivityInput,
                    artifactID: "electrical-standard-connectivity-input", kind: .layout,
                    format: artifactFormat(for: connectivityFormat), context: context)
                let bytes = try await context.infrastructure.loadArtifactContent(for: binding)
                connectivityDocument = try converter.importFromData(bytes, format: connectivityFormat)
                inputArtifacts.append(binding)
            } else {
                connectivityDocument = nil
            }
            if layoutFormat == .def {
                try validateDefaultRouteWidths(document, source: loadedTechnology.sourceLEF)
            }
            if let connectivityDocument, connectivityFormat == .def {
                try validateDefaultRouteWidths(connectivityDocument, source: loadedTechnology.sourceLEF)
            }
            var snapshot = try ElectricalStandardLayoutSnapshotBuilder().build(
                document: document,
                technology: technology,
                topCellName: topCellName,
                sourceFormat: layoutFormat.rawValue,
                connectivityDocument: connectivityDocument,
                connectivitySourceFormat: connectivityInput == nil ? nil : connectivityFormat.rawValue
            )
            snapshot.metadata["sourcePinAccessInputManifestLogicalID"] = "electrical-standard-layout-input-manifest"
            snapshot.metadata["sourcePinAccessInputIdentities"] = String(decoding: try JSONEncoder().encode(
                inputArtifacts.map(\.reference)), as: UTF8.self)
            let inputManifest = try ElectricalSignoffInputArtifactManifest(
                runID: context.runID,
                stageID: stage.stageID,
                inputArtifacts: inputArtifacts
            )
            try inputManifest.validate()
            let derivedGDS: Data?
            if mask != nil, let maximum = derivedGDSByteLimit {
                derivedGDS = try await exportDerivedGDS(document, converter: converter,
                    maximum: maximum, context: context)
            } else {
                derivedGDS = nil
            }
            try await context.checkCancellation()
            let reference = try await context.persistJSONArtifact(
                snapshot,
                artifactID: "electrical-standard-physical-snapshot",
                stageID: stageID,
                fileName: "physical-design-snapshot.json",
                kind: ArtifactKind.layout,
                producer: producer,
                mode: .replaceable
            )
            let manifestReference = try await context.persistJSONArtifact(
                inputManifest,
                artifactID: "electrical-standard-layout-input-manifest",
                stageID: stageID,
                fileName: "standard-layout-inputs.json",
                kind: ArtifactKind.report,
                producer: producer,
                mode: .replaceable
            )
            var artifacts = [manifestReference, reference]
            if let derivedGDS, let publicationByteLimit = derivedGDSByteLimit {
                let output = try await context.persistArtifact(derivedGDS,
                    artifactID: "electrical-standard-derived-gds", stageID: stageID,
                    fileName: "derived-layout.gds", kind: .layout, format: .gdsii,
                    producer: producer, mode: .immutable)
                let lineage = try ElectricalStandardLayoutDerivation(
                    runID: context.runID, stageID: stageID,
                    inputArtifacts: inputArtifacts, output: output, publicationByteLimit: publicationByteLimit)
                let lineageArtifact = try await context.persistJSONArtifact(lineage,
                    artifactID: "electrical-standard-layout-derivation", stageID: stageID,
                    fileName: "standard-layout-derivation.json", producer: producer, mode: .immutable)
                artifacts += [output, lineageArtifact]
            }
            let gate = FlowGateResult(
                gateID: "electrical-standard-layout-import",
                status: .passed,
                diagnostics: []
            )
            return FlowStageResult(
                stageID: stage.stageID,
                status: .succeeded,
                diagnostics: [],
                gates: [gate],
                artifacts: artifacts
            )
        } catch let cancellationError as CancellationError {
            throw cancellationError
        } catch let cancellationError as FlowRunCancellationError {
            throw cancellationError
        } catch let error as LayoutIOError {
            let code: String
            switch error {
            case .missingStandardCellLibrary: code = "ELECTRICAL_STANDARD_CELL_LIBRARY_REQUIRED"
            case .unresolvedCellMaster: code = "ELECTRICAL_STANDARD_CELL_MASTER_UNRESOLVED"
            case .unresolvedTerminal: code = "ELECTRICAL_STANDARD_TERMINAL_UNRESOLVED"
            case .unsupportedSourcePin: code = "ELECTRICAL_STANDARD_PIN_UNSUPPORTED"
            default: return failureResult(stageID: stage.stageID, code: "ELECTRICAL_STANDARD_LAYOUT_IMPORT_FAILED", message: error.localizedDescription)
            }
            return blockedResult(stageID: stage.stageID, code: code, message: error.localizedDescription)
        } catch let error as ElectricalStandardLayoutImportError {
            let code: String
            if case .pinAccessUnavailable = error { code = "ELECTRICAL_SOURCE_PIN_ACCESS_UNAVAILABLE" }
            else { code = "ELECTRICAL_STANDARD_LAYOUT_IMPORT_BLOCKED" }
            return blockedResult(stageID: stage.stageID, code: code, message: error.localizedDescription)
        } catch {
            return failureResult(stageID: stage.stageID, code: "ELECTRICAL_STANDARD_LAYOUT_IMPORT_FAILED", message: String(describing: error))
        }
    }

    private func exportDerivedGDS(_ document: LayoutDocument, converter: MaskDataFormatConverter,
        maximum: UInt64, context: FlowExecutionContext) async throws -> Data {
        let temporary = FileManager.default.temporaryDirectory.appending(
            path: "xcircuite-layout-export-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        let path = temporary.appending(path: "derived.gds")
        let outcome: Swift.Result<Data, any Error>
        do {
            try await context.checkCancellation()
            try converter.exportDocument(document, to: path, format: .gds)
            let handle = try FileHandle(forReadingFrom: path)
            let readOutcome: Swift.Result<Data, any Error>
            do {
                var bytes = Data()
                while true {
                    try await context.checkCancellation()
                    let remaining = maximum - UInt64(bytes.count)
                    let count = remaining >= 65_536 ? 65_536 : Int(remaining) + 1
                    guard let chunk = try handle.read(upToCount: count), !chunk.isEmpty else { break }
                    let actual = UInt64(bytes.count) + UInt64(chunk.count)
                    guard actual <= maximum && actual <= UInt64(Int.max) else {
                        throw ElectricalStandardLayoutImportError.derivedGDSLimitExceeded(
                            maximum: min(maximum, UInt64(Int.max)), actual: actual)
                    }
                    bytes.append(chunk)
                }
                readOutcome = .success(bytes)
            } catch { readOutcome = .failure(error) }
            do { try handle.close() }
            catch {
                let primary: String?
                if case .failure(let failure) = readOutcome { primary = failure.localizedDescription }
                else { primary = nil }
                throw ElectricalStandardLayoutImportError.temporaryExportCleanupFailed(
                    path: path.path, primary: primary, cleanup: error.localizedDescription)
            }
            outcome = readOutcome
        } catch { outcome = .failure(error) }
        do { try FileManager.default.removeItem(at: temporary) }
        catch {
            let primary: String?
            if case .failure(let failure) = outcome { primary = failure.localizedDescription }
            else { primary = nil }
            throw ElectricalStandardLayoutImportError.temporaryExportCleanupFailed(
                path: temporary.path, primary: primary, cleanup: error.localizedDescription)
        }
        return try outcome.get()
    }

    private func validate(stage: FlowStageDefinition, context: FlowExecutionContext) throws {
        guard stage.stageID == stageID else {
            throw ElectricalStandardLayoutImportError.stageMismatch
        }
        guard !context.runID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ElectricalStandardLayoutImportError.stageMismatch
        }
        try FlowIdentifierValidator().validate(stageID, kind: .stageID)
        try FlowIdentifierValidator().validate(toolID, kind: .toolID)
        guard [.gds, .oasis, .def].contains(layoutFormat) else {
            throw ElectricalStandardLayoutImportError.unsupportedLayoutFormat(layoutFormat.rawValue)
        }
        if derivedGDSByteLimit != nil, standardCellLibraryMaskInput == nil {
            throw ElectricalStandardLayoutImportError.unsupportedLayoutFormat("unused derived GDS byte limit")
        }
        if connectivityInput != nil, connectivityFormat != .def {
            throw ElectricalStandardLayoutImportError.unsupportedLayoutFormat(connectivityFormat.rawValue)
        }
    }

    private struct LoadedTechnology: Sendable {
        let database: LayoutTechDatabase
        let sourceLEF: LEFDocument?
        let bindings: [FlowArtifactBinding]
    }

    private func validateDefaultRouteWidths(_ document: LayoutDocument, source: LEFDocument?) throws {
        for shape in document.cells.flatMap(\.shapes) where shape.properties["def.route.kind"] == "net"
            && shape.properties["def.route.width"] == nil {
            guard case let .path(path) = shape.geometry else { continue }
            guard let source else {
                throw ElectricalStandardLayoutImportError.missingPreferredRouteWidth(shape.layer.name)
            }
            let matches = source.layers.filter { $0.name == shape.layer.name && $0.type == .routing }
            guard matches.count == 1, let width = matches[0].width, width.isFinite, width > 0 else {
                throw ElectricalStandardLayoutImportError.missingPreferredRouteWidth(shape.layer.name)
            }
            guard path.width == width else {
                // FIXME(INCOMPLETE_IMPLEMENTATION): The adopted Layout decoder uses MINWIDTH
                // to populate default normal DEF width. Production preparation rejects a
                // mismatch until the decoder retains the actual preferred LEF WIDTH.
                throw ElectricalStandardLayoutImportError.unsupportedRouteGeometry(
                    "decoded default width differs from source LEF preferred WIDTH for layer \(shape.layer.name)"
                )
            }
        }
    }

    private func loadTechnology(context: FlowExecutionContext) async throws -> LoadedTechnology {
        let technology: LayoutTechDatabase
        var sourceLEF: LEFDocument?
        var bindings: [FlowArtifactBinding] = []
        if let injectedTechnology {
            guard technologyInput == nil else {
                throw ElectricalStandardLayoutImportError.malformedGeometry("injected and retained technology provide competing source authorities")
            }
            technology = injectedTechnology
        } else {
            guard let technologyInput else {
                throw ElectricalStandardLayoutImportError.missingTechnology
            }
            guard technologyFormat == .lef || technologyFormat == .json else {
                throw ElectricalStandardLayoutImportError.unsupportedLayoutFormat(technologyFormat.rawValue)
            }
            let binding = try await inputReference(technologyInput,
                artifactID: "electrical-standard-technology-input", kind: .technology,
                format: artifactFormat(for: technologyFormat), context: context)
            let bytes = try await context.infrastructure.loadArtifactContent(for: binding)
            bindings.append(binding)
            if technologyFormat == .lef {
                let document = try LEFLibraryReader.read(bytes)
                sourceLEF = document
                technology = try IRTechLayoutConverter().importTechLibrary(LEFTechIRConverter.toIRTechLibrary(document))
            } else {
                technology = try IRTechLayoutConverter().importTechLibrary(JSONDecoder().decode(IRTechLibrary.self, from: bytes))
            }
        }

        guard let technologyLayerMappingInput else {
            let missingLayers = technology.layers
                .filter { $0.gdsLayer <= 0 }
                .map { $0.id.name }
            guard missingLayers.isEmpty else {
                throw ElectricalStandardLayoutImportError.missingTechnologyLayerMapping(missingLayers.sorted())
            }
            return LoadedTechnology(database: technology, sourceLEF: sourceLEF, bindings: bindings)
        }

        let mappingBinding = try await inputReference(technologyLayerMappingInput,
            artifactID: "electrical-standard-technology-layer-mapping-input", kind: .technology,
            format: .json, context: context)
        let mappingBytes = try await context.infrastructure.loadArtifactContent(for: mappingBinding)
        bindings.append(mappingBinding)
        let mapping: ElectricalStandardLayoutLayerMapping
        do {
            mapping = try JSONDecoder().decode(
                ElectricalStandardLayoutLayerMapping.self,
                from: mappingBytes
            )
        } catch {
            throw ElectricalStandardLayoutImportError.invalidTechnologyLayerMapping(
                error.localizedDescription
            )
        }
        return LoadedTechnology(database: try mapping.apply(to: technology), sourceLEF: sourceLEF, bindings: bindings)
    }

    private func inputReference(
        _ input: XcircuiteFlowInputReference,
        artifactID: String,
        kind: ArtifactKind,
        format: ArtifactFormat,
        context: FlowExecutionContext
    ) async throws -> FlowArtifactBinding {
        let resolved = try await input.resolveArtifactReference(
            projectRoot: try context.xcircuiteProjectRoot(),
            runDirectory: try context.xcircuiteRunDirectory(),
            infrastructure: context.infrastructure,
            artifactID: artifactID,
            kind: kind,
            format: format
        )
        return try FlowArtifactBinding(logicalID: artifactID, reference: resolved.reference,
            availability: resolved.availability, producer: resolved.producer)
    }

    private func artifactFormat(for format: LayoutFileFormat) -> ArtifactFormat {
        switch format {
        case .json:
            return .json
        case .gds:
            return .gdsii
        case .oasis:
            return .oasis
        case .lef:
            return .lef
        case .def:
            return .def
        case .cif, .dxf, .odb:
            return .raw
        }
    }

    private func blockedResult(stageID: String, code: String, message: String) -> FlowStageResult {
        let diagnostic = FlowDiagnostic(severity: .error, code: code, message: message)
        return FlowStageResult(
            stageID: stageID,
            status: .blocked,
            diagnostics: [diagnostic],
            gates: [FlowGateResult(gateID: "electrical-standard-layout-import", status: .blocked, diagnostics: [diagnostic])]
        )
    }

    private func failureResult(stageID: String, code: String, message: String) -> FlowStageResult {
        let diagnostic = FlowDiagnostic(severity: .error, code: code, message: message)
        return FlowStageResult(
            stageID: stageID,
            status: .failed,
            diagnostics: [diagnostic],
            gates: [FlowGateResult(gateID: "electrical-standard-layout-import", status: .failed, diagnostics: [diagnostic])]
        )
    }
}
