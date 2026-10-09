import CircuiteFoundation
import CoreSpice
import CoreSpiceIO
import DesignFlowKernel
import Foundation

public struct ProfileSimulationRequest: Sendable, Hashable, Codable {
    public let schemaVersion: Int
    public let profile: ProfileExecutionProfileRequest
    public let circuit: ProfileExecutionProfileRequest.Source
    public let routes: [ProfileSPICERoute]
    public let settings: ProfileSPICESettings
    public let expectedConfigurationIdentity: ContentDigest?
    public init(schemaVersion: Int = 1, profile: ProfileExecutionProfileRequest,
                circuit: ProfileExecutionProfileRequest.Source, routes: [ProfileSPICERoute],
                settings: ProfileSPICESettings, expectedConfigurationIdentity: ContentDigest? = nil) {
        self.schemaVersion = schemaVersion; self.profile = profile; self.circuit = circuit
        self.routes = routes; self.settings = settings; self.expectedConfigurationIdentity = expectedConfigurationIdentity
    }
}
