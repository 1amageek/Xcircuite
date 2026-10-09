import CircuiteFoundation
import Database
import DesignDatabaseCore
import DesignDatabaseRuntime
import DesignFlowKernel
import Foundation
import PDKDesignDatabaseRuntimeAdapter
import PDKDesignDatabaseSchema
import Testing
import XcircuiteDatabaseProviders
import XcircuiteFlowCLISupport
@testable import Xcircuite

struct ProfileDatabaseAuthorizer: DesignDatabaseAuthorizing {
    var allowRead: Bool = true
    func authorizeRequestedGrants(_ requestedGrants: DesignDatabaseAuthorizationGrantSet,
        for subjectScopeID: DesignAuthorizationSubjectScopeID) async throws(DesignDatabaseError) -> DesignDatabaseAuthorizationGrantSet {
        try check(subjectScopeID); return .init(requestedGrants.grants.filter { allowRead || $0 != .read })
    }
    func authorize(_ grant: DesignDatabaseAuthorizationGrant,
        for subjectScopeID: DesignAuthorizationSubjectScopeID) async throws(DesignDatabaseError) {
        try check(subjectScopeID)
    }
    private func check(_ subjectScopeID: DesignAuthorizationSubjectScopeID) throws(DesignDatabaseError) {
        guard subjectScopeID.high == 561, subjectScopeID.low == 3,
              RequestAuthorization.context.principal?.roles.contains(DesignDatabaseRuntimeStorageSecurity.administratorRole) != true else {
            throw .corruption("Profile fixture public authorization scope or role mismatch.")
        }
    }
}
