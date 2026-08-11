import CircuiteFoundation
import DesignDatabaseCore
import Foundation

/// Location-independent exact dependency graph resolved for one design revision.
public struct ResolvedDesignDependencyGraph: Codable, Sendable, Hashable {
    public static let currentSchemaVersion = 1

    public struct Node: Codable, Sendable, Hashable {
        public enum Target: Codable, Sendable, Hashable {
            case databaseRevision(
                revision: DesignRevisionReference,
                stateDigest: ContentDigest,
                designSchemaBundleDigest: ContentDigest
            )
            case artifact(ArtifactID)
        }

        public let nodeID: String
        public let semanticRole: String
        public let target: Target

        public init(
            nodeID: String,
            semanticRole: String,
            target: Target
        ) throws(ResolvedDesignDependencyGraphError) {
            guard Self.isValidToken(nodeID) else {
                throw .invalidToken(field: "nodeID", value: nodeID)
            }
            guard Self.isValidToken(semanticRole) else {
                throw .invalidToken(
                    field: "semanticRole",
                    value: semanticRole
                )
            }
            self.nodeID = nodeID
            self.semanticRole = semanticRole
            self.target = target
        }

        private static func isValidToken(_ value: String) -> Bool {
            !value.isEmpty
                && value.utf8.count <= 512
                && value.first?.isWhitespace != true
                && value.last?.isWhitespace != true
        }
    }

    public struct Edge: Codable, Sendable, Hashable {
        public let dependencyID: DesignDependencyID
        public let sourceNodeID: String
        public let targetNodeID: String
        public let semanticRole: String
        public let interfaceDigest: ContentDigest
        public let requiredSchemas: [DesignSchemaBundleMember]
        public let requiredCapabilities: [DesignCapabilityRequirement]
        public let retentionContractIdentity: String

        public init(
            dependencyID: DesignDependencyID,
            sourceNodeID: String,
            targetNodeID: String,
            semanticRole: String,
            interfaceDigest: ContentDigest,
            requiredSchemas: [DesignSchemaBundleMember] = [],
            requiredCapabilities: [DesignCapabilityRequirement] = [],
            retentionContractIdentity: String
        ) throws(ResolvedDesignDependencyGraphError) {
            for (field, value) in [
                ("sourceNodeID", sourceNodeID),
                ("targetNodeID", targetNodeID),
                ("semanticRole", semanticRole),
                ("retentionContractIdentity", retentionContractIdentity),
            ] where value.isEmpty {
                throw .invalidToken(field: field, value: value)
            }
            self.dependencyID = dependencyID
            self.sourceNodeID = sourceNodeID
            self.targetNodeID = targetNodeID
            self.semanticRole = semanticRole
            self.interfaceDigest = interfaceDigest
            self.requiredSchemas = requiredSchemas.sorted()
            self.requiredCapabilities = requiredCapabilities.sorted {
                $0.capabilityID < $1.capabilityID
            }
            self.retentionContractIdentity = retentionContractIdentity
        }
    }

    public let schemaVersion: Int
    public let rootRevision: DesignRevisionReference
    public let rootNodeID: String
    public let dependencyRootDigest: ContentDigest
    public let semanticGraphDigest: ContentDigest
    public let nodes: [Node]
    public let edges: [Edge]

    public init(
        rootRevision: DesignRevisionReference,
        rootNodeID: String,
        dependencyRootDigest: ContentDigest,
        semanticGraphDigest: ContentDigest,
        nodes: [Node],
        edges: [Edge]
    ) throws(ResolvedDesignDependencyGraphError) {
        guard dependencyRootDigest.algorithm == .sha256 else {
            throw .invalidDigest(field: "dependencyRootDigest")
        }
        guard semanticGraphDigest.algorithm == .sha256 else {
            throw .invalidDigest(field: "semanticGraphDigest")
        }
        var nodesByID: [String: Node] = [:]
        for node in nodes {
            guard nodesByID.updateValue(node, forKey: node.nodeID) == nil else {
                throw .duplicateNodeID(node.nodeID)
            }
        }
        guard let rootNode = nodesByID[rootNodeID],
              case .databaseRevision(let revision, _, _) = rootNode.target,
              revision == rootRevision else {
            throw .rootNodeMismatch
        }
        var edgeIdentities = Set<Edge>()
        for edge in edges {
            guard nodesByID[edge.sourceNodeID] != nil,
                  nodesByID[edge.targetNodeID] != nil else {
                throw .edgeReferencesUnknownNode
            }
            guard edgeIdentities.insert(edge).inserted else {
                throw .duplicateEdge
            }
        }
        self.schemaVersion = Self.currentSchemaVersion
        self.rootRevision = rootRevision
        self.rootNodeID = rootNodeID
        self.dependencyRootDigest = dependencyRootDigest
        self.semanticGraphDigest = semanticGraphDigest
        self.nodes = nodes.sorted { $0.nodeID < $1.nodeID }
        self.edges = edges.sorted {
            (
                $0.sourceNodeID,
                $0.targetNodeID,
                $0.dependencyID.rawValue,
                $0.semanticRole,
                $0.interfaceDigest.algorithm.rawValue
                    + ":"
                    + $0.interfaceDigest.hexadecimalValue
            ) < (
                $1.sourceNodeID,
                $1.targetNodeID,
                $1.dependencyID.rawValue,
                $1.semanticRole,
                $1.interfaceDigest.algorithm.rawValue
                    + ":"
                    + $1.interfaceDigest.hexadecimalValue
            )
        }
    }

    public func canonicalData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

public enum ResolvedDesignDependencyGraphError: Error, Sendable, Hashable {
    case invalidToken(field: String, value: String)
    case invalidDigest(field: String)
    case duplicateNodeID(String)
    case rootNodeMismatch
    case edgeReferencesUnknownNode
    case duplicateEdge
}
