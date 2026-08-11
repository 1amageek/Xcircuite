public struct XcircuiteDesignExportRegistry: Sendable {
    private let exporters: [String: any XcircuiteDesignExporting]

    public init(
        exporters: [any XcircuiteDesignExporting]
    ) throws(XcircuiteDesignExportRegistryError) {
        var indexed: [String: any XcircuiteDesignExporting] = [:]
        for exporter in exporters {
            guard Self.isValidKey(exporter.exporterKey) else {
                throw .invalidExporterKey(exporter.exporterKey)
            }
            guard Self.isValidSchemaID(exporter.documentSchemaID) else {
                throw .invalidDocumentSchemaID(exporter.documentSchemaID)
            }
            guard indexed[exporter.exporterKey] == nil else {
                throw .duplicateExporterKey(exporter.exporterKey)
            }
            indexed[exporter.exporterKey] = exporter
        }
        self.exporters = indexed
    }

    public var exporterKeys: [String] {
        exporters.keys.sorted()
    }

    public func exporter(
        for key: String
    ) throws(XcircuiteDesignExportRegistryError)
        -> any XcircuiteDesignExporting {
        guard let exporter = exporters[key] else {
            throw .exporterNotRegistered(key)
        }
        return exporter
    }

    public static func canonical()
        throws(XcircuiteDesignExportRegistryError) -> Self {
        try Self(exporters: [
            XcircuiteLogicDesignExporter(),
            XcircuitePDKDesignExporter(),
            XcircuiteStandardCellLibraryDesignExporter(),
            XcircuiteCircuitDesignExporter(),
            XcircuiteLayoutDesignExporter(),
            XcircuitePhysicalDesignExporter(),
            XcircuiteParasiticDesignExporter(),
            XcircuiteTimingDesignExporter(),
            XcircuiteDFTDesignExporter(),
        ])
    }

    private static func isValidKey(_ value: String) -> Bool {
        guard !value.isEmpty, value.utf8.count <= 128 else { return false }
        return value.utf8.allSatisfy {
            ($0 >= 0x30 && $0 <= 0x39)
                || ($0 >= 0x41 && $0 <= 0x5a)
                || ($0 >= 0x61 && $0 <= 0x7a)
                || $0 == 0x2d
                || $0 == 0x2e
        }
    }

    private static func isValidSchemaID(_ value: String) -> Bool {
        !value.isEmpty
            && value.utf8.count <= 256
            && value.first?.isWhitespace != true
            && value.last?.isWhitespace != true
    }
}

public enum XcircuiteDesignExportRegistryError:
    Error,
    Sendable,
    Hashable
{
    case invalidExporterKey(String)
    case invalidDocumentSchemaID(String)
    case duplicateExporterKey(String)
    case exporterNotRegistered(String)
}
