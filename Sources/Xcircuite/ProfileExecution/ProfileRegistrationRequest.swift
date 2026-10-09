import Foundation

/// Typed source input for canonical.replace.pdk.profile, independently freshly admitted.
public struct ProfileRegistrationRequest: Sendable, Hashable, Codable {
    public let schemaVersion: Int
    public let profile: ProfileExecutionProfileRequest
    public init(profile: ProfileExecutionProfileRequest) {
        self.schemaVersion = 1; self.profile = profile
    }
}
