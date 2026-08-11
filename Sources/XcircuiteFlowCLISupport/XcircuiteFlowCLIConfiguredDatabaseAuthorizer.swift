import CircuiteFoundation
import DesignDatabaseCore

public struct XcircuiteFlowCLIConfiguredDatabaseAuthorizer:
    DesignDatabaseAuthorizing,
    Sendable
{
    private let authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID
    private let availableAuthorization: DesignDatabaseAuthorizationGrantSet

    public init(
        authorizationSubjectScopeID: DesignAuthorizationSubjectScopeID,
        availableAuthorization: DesignDatabaseAuthorizationGrantSet
    ) {
        self.authorizationSubjectScopeID = authorizationSubjectScopeID
        self.availableAuthorization = availableAuthorization
    }

    public func authorizeRequestedGrants(
        _ requestedGrants: DesignDatabaseAuthorizationGrantSet,
        for subjectScopeID: DesignAuthorizationSubjectScopeID
    ) async throws(DesignDatabaseError) -> DesignDatabaseAuthorizationGrantSet {
        guard subjectScopeID == authorizationSubjectScopeID else {
            throw .unauthorized(
                grant: requestedGrants.grants.first ?? .read,
                subjectScopeID: subjectScopeID
            )
        }
        guard requestedGrants.isSubset(of: availableAuthorization) else {
            guard let denied = requestedGrants.grants.first(where: {
                !availableAuthorization.contains($0)
            }) else {
                throw .corruption(
                    "Configured authorization subset evaluation was inconsistent."
                )
            }
            throw .unauthorized(
                grant: denied,
                subjectScopeID: subjectScopeID
            )
        }
        return requestedGrants
    }

    public func authorize(
        _ grant: DesignDatabaseAuthorizationGrant,
        for subjectScopeID: DesignAuthorizationSubjectScopeID
    ) async throws(DesignDatabaseError) {
        guard subjectScopeID == authorizationSubjectScopeID,
              availableAuthorization.contains(grant) else {
            throw .unauthorized(
                grant: grant,
                subjectScopeID: subjectScopeID
            )
        }
    }
}
