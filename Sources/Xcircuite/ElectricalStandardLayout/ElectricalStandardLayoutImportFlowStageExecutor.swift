import CircuiteFoundation
import DesignFlowKernel
import Foundation
import LayoutCore
import LayoutIO
import LayoutTech
import LEF
import PhysicalDesignCore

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
            let layoutURL = try await layoutInput.resolveExisting(
                projectRoot: try context.xcircuiteProjectRoot(),
                runDirectory: try context.xcircuiteRunDirectory(),
                infrastructure: context.infrastructure
            )
            let loadedTechnology = try await loadTechnology(context: context)
            let technology = loadedTechnology.database
            var inputArtifacts = [try await inputReference(
                layoutInput,
                artifactID: "electrical-standard-layout-input",
                kind: .layout,
                format: artifactFormat(for: layoutFormat),
                context: context
            )]
            if let technologyInput {
                inputArtifacts.append(try await inputReference(
                    technologyInput,
                    artifactID: "electrical-standard-technology-input",
                    kind: .technology,
                    format: artifactFormat(for: technologyFormat),
                    context: context
                ))
            }
            if let technologyLayerMappingInput {
                inputArtifacts.append(try await inputReference(
                    technologyLayerMappingInput,
                    artifactID: "electrical-standard-technology-layer-mapping-input",
                    kind: .technology,
                    format: .json,
                    context: context
                ))
            }
            let document = try MaskDataFormatConverter(tech: technology).importDocument(
                from: layoutURL,
                format: layoutFormat
            )
            let connectivityDocument: LayoutDocument?
            if let connectivityInput {
                let connectivityURL = try await connectivityInput.resolveExisting(
                    projectRoot: try context.xcircuiteProjectRoot(),
                    runDirectory: try context.xcircuiteRunDirectory(),
                    infrastructure: context.infrastructure
                )
                connectivityDocument = try MaskDataFormatConverter(tech: technology).importDocument(
                    from: connectivityURL,
                    format: connectivityFormat
                )
                inputArtifacts.append(try await inputReference(
                    connectivityInput,
                    artifactID: "electrical-standard-connectivity-input",
                    kind: .layout,
                    format: artifactFormat(for: connectivityFormat),
                    context: context
                ))
            } else {
                connectivityDocument = nil
            }
            if layoutFormat == .def {
                try validateDefaultRouteWidths(document, source: loadedTechnology.sourceLEF)
            }
            if let connectivityDocument, connectivityFormat == .def {
                try validateDefaultRouteWidths(connectivityDocument, source: loadedTechnology.sourceLEF)
            }
            let snapshot = try ElectricalStandardLayoutSnapshotBuilder().build(
                document: document,
                technology: technology,
                topCellName: topCellName,
                sourceFormat: layoutFormat.rawValue,
                connectivityDocument: connectivityDocument,
                connectivitySourceFormat: connectivityInput == nil ? nil : connectivityFormat.rawValue
            )
            try await context.checkCancellation()
            let reference = try await context.persistJSONArtifact(
                snapshot,
                artifactID: "electrical-standard-physical-snapshot",
                stageID: stageID,
                fileName: "physical-design-snapshot.json",
                kind: ArtifactKind.layout,
                mode: .replaceable
            )
            let inputManifest = try ElectricalSignoffInputArtifactManifest(
                runID: context.runID,
                stageID: stage.stageID,
                inputArtifacts: inputArtifacts
            )
            try inputManifest.validate()
            let manifestReference = try await context.persistJSONArtifact(
                inputManifest,
                artifactID: "electrical-standard-layout-input-manifest",
                stageID: stageID,
                fileName: "standard-layout-inputs.json",
                kind: ArtifactKind.report,
                mode: .replaceable
            )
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
                artifacts: [manifestReference, reference]
            )
        } catch let cancellationError as FlowRunCancellationError {
            throw cancellationError
        } catch let error as ElectricalStandardLayoutImportError {
            return blockedResult(stageID: stage.stageID, code: "ELECTRICAL_STANDARD_LAYOUT_IMPORT_BLOCKED", message: error.localizedDescription)
        } catch {
            return failureResult(stageID: stage.stageID, code: "ELECTRICAL_STANDARD_LAYOUT_IMPORT_FAILED", message: String(describing: error))
        }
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
        if connectivityInput != nil, connectivityFormat != .def {
            throw ElectricalStandardLayoutImportError.unsupportedLayoutFormat(connectivityFormat.rawValue)
        }
    }

    private struct LoadedTechnology: Sendable {
        let database: LayoutTechDatabase
        let sourceLEF: LEFDocument?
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
                // FIXME(INCOMPLETE_IMPLEMENTATION): The frozen Layout decoder uses MINWIDTH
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
        if let injectedTechnology {
            technology = injectedTechnology
        } else {
            guard let technologyInput else {
                throw ElectricalStandardLayoutImportError.missingTechnology
            }
            guard technologyFormat == .lef || technologyFormat == .json else {
                throw ElectricalStandardLayoutImportError.unsupportedLayoutFormat(technologyFormat.rawValue)
            }
            let url = try await technologyInput.resolveExisting(
                projectRoot: try context.xcircuiteProjectRoot(),
                runDirectory: try context.xcircuiteRunDirectory(),
                infrastructure: context.infrastructure
            )
            if technologyFormat == .lef {
                let document = try LEFLibraryReader.read(Data(contentsOf: url))
                sourceLEF = document
                technology = try IRTechLayoutConverter().importTechLibrary(LEFTechIRConverter.toIRTechLibrary(document))
            } else {
                technology = try TechFormatConverter().loadTech(from: url)
            }
        }

        guard let technologyLayerMappingInput else {
            let missingLayers = technology.layers
                .filter { $0.gdsLayer <= 0 }
                .map { $0.id.name }
            guard missingLayers.isEmpty else {
                throw ElectricalStandardLayoutImportError.missingTechnologyLayerMapping(missingLayers.sorted())
            }
            return LoadedTechnology(database: technology, sourceLEF: sourceLEF)
        }

        let mappingURL = try await technologyLayerMappingInput.resolveExisting(
            projectRoot: try context.xcircuiteProjectRoot(),
            runDirectory: try context.xcircuiteRunDirectory(),
            infrastructure: context.infrastructure
        )
        let mapping: ElectricalStandardLayoutLayerMapping
        do {
            mapping = try JSONDecoder().decode(
                ElectricalStandardLayoutLayerMapping.self,
                from: Data(contentsOf: mappingURL)
            )
        } catch {
            throw ElectricalStandardLayoutImportError.invalidTechnologyLayerMapping(
                error.localizedDescription
            )
        }
        return LoadedTechnology(database: try mapping.apply(to: technology), sourceLEF: sourceLEF)
    }

    private func inputReference(
        _ input: XcircuiteFlowInputReference,
        artifactID: String,
        kind: ArtifactKind,
        format: ArtifactFormat,
        context: FlowExecutionContext
    ) async throws -> FlowArtifactBinding {
        try await input.resolveArtifactReference(
            projectRoot: try context.xcircuiteProjectRoot(),
            runDirectory: try context.xcircuiteRunDirectory(),
            infrastructure: context.infrastructure,
            artifactID: artifactID,
            kind: kind,
            format: format
        )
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
