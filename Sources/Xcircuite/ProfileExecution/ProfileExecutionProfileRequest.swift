import CircuiteFoundation
import DesignFlowKernel
import Foundation
import PDKCore

public struct ProfileExecutionProfileRequest: Sendable, Hashable, Codable {
    public struct Source: Sendable, Hashable, Codable {
        public let key: String
        public let logicalRoute: String
        public let binding: FlowArtifactBinding
        public init(key: String, logicalRoute: String, binding: FlowArtifactBinding) {
            self.key = key; self.logicalRoute = logicalRoute; self.binding = binding
        }
    }
    public struct DatabaseScope: Sendable, Hashable, Codable {
        public let mountID: XcircuiteDatabaseMountID
        public let databaseID: DesignDatabaseID
        public let revision: DesignRevisionReference
        public let facetRootDigest: ContentDigest
        public let dependencyLockDigest: ContentDigest
        public let readBudget: PDKProfileReadPolicy
        public init(mountID: XcircuiteDatabaseMountID, databaseID: DesignDatabaseID,
                    revision: DesignRevisionReference, facetRootDigest: ContentDigest,
                    dependencyLockDigest: ContentDigest, readBudget: PDKProfileReadPolicy = .init()) {
            self.mountID = mountID; self.databaseID = databaseID; self.revision = revision
            self.facetRootDigest = facetRootDigest; self.dependencyLockDigest = dependencyLockDigest; self.readBudget = readBudget
        }
    }
    public let definition: FlowArtifactBinding
    public let manifest: FlowArtifactBinding
    public let sources: [Source]
    public let expectedProfileIdentity: ContentDigest
    public let database: DatabaseScope?
    public let requirementIDs: [String]
    public let cornerIDs: [String]
    public let inspectionPolicyIdentity: String
    public let admissionBudget: PDKAdmissionBudget
    public let consumptionBudget: PDKAdmissionBudget
    public let accessBudget: ArtifactAccessBudget
    public init(definition: FlowArtifactBinding, manifest: FlowArtifactBinding, sources: [Source],
                expectedProfileIdentity: ContentDigest, database: DatabaseScope? = nil,
                requirementIDs: [String], cornerIDs: [String], inspectionPolicyIdentity: String,
                admissionBudget: PDKAdmissionBudget, consumptionBudget: PDKAdmissionBudget, accessBudget: ArtifactAccessBudget) {
        self.definition = definition; self.manifest = manifest; self.sources = sources
        self.expectedProfileIdentity = expectedProfileIdentity; self.database = database
        self.requirementIDs = requirementIDs; self.cornerIDs = cornerIDs; self.inspectionPolicyIdentity = inspectionPolicyIdentity
        self.admissionBudget = admissionBudget; self.consumptionBudget = consumptionBudget; self.accessBudget = accessBudget
    }
}
