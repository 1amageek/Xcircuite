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

struct ProfileDatabaseHost: XcircuiteFlowCLIDatabaseHosting {
    let root: URL
    let profileID: XcircuiteDatabaseProviderProfileID
    var allowRead: Bool = true
    func runtime() throws -> XcircuiteWorkspaceRuntime {
        try .init(providerRegistry: .init([.init(profileID: profileID,
            containerProvider: XcircuiteManagedLocalSQLiteContainerProvider(rootDirectory: root.appending(path: "database")))]),
            authorizationSubjectScopeID: .init(high: 561, low: 3), authorizer: ProfileDatabaseAuthorizer(allowRead: allowRead))
    }
    func openWorkspace(projectRoot: URL, manifest: XcircuiteProjectManifest) async throws -> XcircuiteWorkspaceSession {
        guard projectRoot.resolvingSymlinksInPath().standardizedFileURL.path == root.resolvingSymlinksInPath().standardizedFileURL.path else { throw ProfileExecutionError.authorityUnavailable }
        return try await runtime().open(manifest: manifest)
    }
}
