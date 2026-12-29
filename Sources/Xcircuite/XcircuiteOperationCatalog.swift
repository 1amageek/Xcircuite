/// The operations that the current registry can execute.
///
/// The catalog is a projection of registered handlers. It contains no operation that
/// lacks a handler, and it does not rank or recommend an operation.
public struct XcircuiteOperationCatalog: Codable, Sendable, Hashable {
    /// The schema version of the encoded catalog.
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    /// The registered operations, ordered by domain and operation identifier.
    public let operations: [XcircuiteOperationCatalogEntry]

    /// Creates the catalog of `registry`.
    public init(registry: XcircuiteOperationRegistry) {
        schemaVersion = Self.currentSchemaVersion
        let stages = registry.stageRegistrations.map { stage in
            Self.entry(for: stage.registration, in: registry)
        }
        let mutations = registry.mutationRegistrations.map { mutation in
            Self.entry(
                for: mutation.registration,
                in: registry,
                inputSchemaID: mutation.inputSchemaID,
                targetFacetIDs: mutation.targetFacetIDs.map(\.rawValue).sorted(),
                requiredVerification: mutation.requiredVerification
            )
        }
        let imports = registry.stageThenImportRegistrations.map { stageThenImport in
            Self.entry(
                for: stageThenImport.registration,
                in: registry,
                inputSchemaID: stageThenImport.inputSchemaID,
                targetFacetIDs: stageThenImport.targetFacetIDs.map(\.rawValue).sorted(),
                requiredVerification: stageThenImport.requiredVerification
            )
        }
        operations = (stages + mutations + imports).sorted {
            $0.registration.key < $1.registration.key
        }
    }

    private static func entry(
        for registration: XcircuiteOperationRegistration,
        in registry: XcircuiteOperationRegistry,
        inputSchemaID: String? = nil,
        targetFacetIDs: [String] = [],
        requiredVerification: [XcircuiteVerificationRequirement] = []
    ) -> XcircuiteOperationCatalogEntry {
        XcircuiteOperationCatalogEntry(
            registration: registration,
            readiness: registry.readiness(for: registration.key),
            inputSchemaID: inputSchemaID,
            targetFacetIDs: targetFacetIDs,
            requiredVerification: requiredVerification,
            blockerReasonCode: registry.blocker(for: registration.key)?.reasonCode
        )
    }
}
