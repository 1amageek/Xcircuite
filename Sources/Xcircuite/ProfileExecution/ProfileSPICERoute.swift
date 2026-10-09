import CoreSpiceIO
import Foundation

public struct ProfileSPICERoute: Sendable, Hashable, Codable {
    public let parentKey: String
    public let childKey: String
    public let literalRoute: String
    public let kind: String
    public let selectedSection: String?
    public init(parentKey: String, childKey: String, literalRoute: String, kind: String, selectedSection: String? = nil) {
        self.parentKey = parentKey; self.childKey = childKey; self.literalRoute = literalRoute
        self.kind = kind; self.selectedSection = selectedSection
    }
    func domain() throws -> SPICESourceCatalogRoute {
        guard let kind = SPICESourceDependencyEvent.Kind(rawValue: kind) else { throw ProfileExecutionError.invalidRequest("SPICE route kind") }
        return .init(parentKey: parentKey, childKey: childKey, literalRoute: literalRoute, kind: kind, selectedSection: selectedSection)
    }
}
