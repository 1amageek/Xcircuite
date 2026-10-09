import Foundation
import STAEngine
import TimingCore

public struct ProfileSTARequest: Sendable, Hashable, Codable {
    public let schemaVersion: Int
    public let profile: ProfileExecutionProfileRequest
    public let request: STARequest
    public init(schemaVersion: Int = 1, profile: ProfileExecutionProfileRequest, request: STARequest) {
        self.schemaVersion = schemaVersion; self.profile = profile; self.request = request
    }
}
