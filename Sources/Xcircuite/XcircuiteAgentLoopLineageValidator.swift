import CircuiteFoundation
import CircuiteFoundationCrypto
import DesignDatabaseCore
import DesignFlowKernel
import Foundation
import ReleaseCore

public struct XcircuiteAgentLoopLineageValidator: Sendable {
    private let operationRegistry: XcircuiteOperationRegistry

    public init(operationRegistry: XcircuiteOperationRegistry) {
        self.operationRegistry = operationRegistry
    }

    public func validate(
        _ lineage: XcircuiteAgentLoopLineage
    ) throws {
        guard lineage.schemaVersion == XcircuiteAgentLoopLineage.currentSchemaVersion else {
            throw XcircuiteAgentLoopLineageValidationError.unsupportedSchemaVersion(
                lineage.schemaVersion
            )
        }
        for (field, value) in [
            ("lineageID", lineage.lineageID),
            ("runID", lineage.runID),
        ] where value.isEmpty {
            throw XcircuiteAgentLoopLineageValidationError.emptyIdentity(field)
        }
        try validateArtifactInventory(lineage.artifacts)
        try validateDependencyResolution(lineage)
        try validatePlanning(lineage)
        try validateMutation(lineage)
        try validateVerification(lineage)
        try validatePromotion(lineage)
        try validateRelease(lineage)
    }

    private func validateDependencyResolution(
        _ lineage: XcircuiteAgentLoopLineage
    ) throws {
        let graph = lineage.dependencyGraph
        let evidence = lineage.dependencyResolutionEvidence
        let scope = lineage.candidatePlan.editScope
        let validatedGraph: ResolvedDesignDependencyGraph
        do {
            validatedGraph = try ResolvedDesignDependencyGraph(
                rootRevision: graph.rootRevision,
                rootNodeID: graph.rootNodeID,
                dependencyRootDigest: graph.dependencyRootDigest,
                semanticGraphDigest: graph.semanticGraphDigest,
                nodes: graph.nodes,
                edges: graph.edges
            )
        } catch {
            throw XcircuiteAgentLoopLineageValidationError
                .dependencyResolutionInvalid(String(describing: error))
        }
        guard graph.schemaVersion
                == ResolvedDesignDependencyGraph.currentSchemaVersion,
              validatedGraph == graph else {
            throw XcircuiteAgentLoopLineageValidationError
                .dependencyResolutionInvalid("The semantic graph is not canonical.")
        }
        let validatedEvidence: DesignDependencyResolutionEvidence
        do {
            validatedEvidence = try DesignDependencyResolutionEvidence(
                semanticGraphDigest: evidence.semanticGraphDigest,
                targetMountID: evidence.targetMountID,
                authorizationSubjectScopeID: evidence.authorizationSubjectScopeID,
                mounts: evidence.mounts,
                artifacts: evidence.artifacts,
                retentions: evidence.retentions,
                interfaces: evidence.interfaces,
                retentionVerification: evidence.retentionVerification,
                budget: evidence.budget,
                accounting: evidence.accounting,
                provenance: evidence.provenance
            )
        } catch {
            throw XcircuiteAgentLoopLineageValidationError
                .dependencyResolutionInvalid(String(describing: error))
        }
        guard evidence.schemaVersion
                == DesignDependencyResolutionEvidence.currentSchemaVersion,
              validatedEvidence == evidence,
              graph.rootRevision == scope.baseRevision,
              graph.dependencyRootDigest == scope.dependencyRootDigest,
              graph.semanticGraphDigest == scope.semanticGraphDigest,
              evidence.semanticGraphDigest == scope.semanticGraphDigest,
              evidence.targetMountID == scope.targetMountID,
              evidence.accounting.nodeCount == UInt64(graph.nodes.count),
              evidence.accounting.edgeCount == UInt64(graph.edges.count) else {
            throw XcircuiteAgentLoopLineageValidationError
                .dependencyResolutionInvalid(
                    "The graph, resolution evidence, and edit scope do not match."
                )
        }
        guard let targetMount = evidence.mounts.first(where: {
            $0.mountID == scope.targetMountID
        }), case .mounted(let targetRevisions, _, _) = targetMount.outcome,
              targetRevisions.contains(scope.baseRevision) else {
            throw XcircuiteAgentLoopLineageValidationError
                .dependencyResolutionInvalid(
                    "The target mount does not bind the exact base revision."
                )
        }
        try validateSemanticDependencyIdentity(graph)
        try validateDependencyEvidenceBindings(
            graph: graph,
            evidence: evidence,
            retainedContentArtifacts: lineage.artifacts
                .dependencyContentArtifacts,
            retainedVerificationArtifacts: lineage.artifacts
                .dependencyVerificationArtifacts
        )
        let graphData: Data
        let evidenceData: Data
        let graphDigest: ContentDigest
        let evidenceDigest: ContentDigest
        do {
            graphData = try graph.canonicalData()
            evidenceData = try evidence.canonicalData()
            let digester = SHA256ContentDigester()
            graphDigest = try digester.digest(data: graphData)
            evidenceDigest = try digester.digest(data: evidenceData)
        } catch {
            throw XcircuiteAgentLoopLineageValidationError
                .dependencyResolutionInvalid(String(describing: error))
        }
        guard lineage.artifacts.dependencyGraph.reference.digest == graphDigest,
              lineage.artifacts.dependencyGraph.reference.byteCount
                == UInt64(graphData.count),
              lineage.artifacts.dependencyResolutionEvidence.reference.digest
                == evidenceDigest,
              lineage.artifacts.dependencyResolutionEvidence.reference.byteCount
                == UInt64(evidenceData.count),
              evidenceDigest == scope.resolutionEvidenceDigest else {
            throw XcircuiteAgentLoopLineageValidationError
                .dependencyResolutionInvalid(
                    "The retained dependency artifacts do not match the exact scope."
                )
        }
    }

    private func validateSemanticDependencyIdentity(
        _ graph: ResolvedDesignDependencyGraph
    ) throws {
        let nodesByID = Dictionary(
            uniqueKeysWithValues: graph.nodes.map { ($0.nodeID, $0) }
        )
        var semanticNodes: [DesignSemanticDependencyGraphIdentity.Node] = []
        for node in graph.nodes where node.nodeID != graph.rootNodeID {
            do {
                switch node.target {
                case .databaseRevision(
                    let revision,
                    let stateDigest,
                    let designSchemaBundleDigest
                ):
                    semanticNodes.append(
                        try DesignSemanticDependencyGraphIdentity.Node(
                            target: .databaseRevision(revision),
                            stateDigest: stateDigest,
                            designSchemaBundleDigest: designSchemaBundleDigest
                        )
                    )
                case .artifact(let artifactID):
                    semanticNodes.append(
                        try DesignSemanticDependencyGraphIdentity.Node(
                            target: .artifactContent(artifactID)
                        )
                    )
                }
            } catch {
                throw XcircuiteAgentLoopLineageValidationError
                    .dependencyResolutionInvalid(String(describing: error))
            }
        }

        var semanticEdges: [DesignSemanticDependencyGraphIdentity.Edge] = []
        var rootEntries: [DesignDependencyLockEntry] = []
        var adjacency: [String: [String]] = [:]
        for edge in graph.edges {
            guard let sourceNode = nodesByID[edge.sourceNodeID],
                  let targetNode = nodesByID[edge.targetNodeID] else {
                throw XcircuiteAgentLoopLineageValidationError
                    .dependencyResolutionInvalid(
                        "A semantic edge references an absent node."
                    )
            }
            let source: DesignSemanticDependencyGraphIdentity.Source
            if edge.sourceNodeID == graph.rootNodeID {
                source = .root
            } else if case .databaseRevision(let revision, _, _)
                = sourceNode.target {
                source = .databaseRevision(revision)
            } else {
                throw XcircuiteAgentLoopLineageValidationError
                    .dependencyResolutionInvalid(
                        "An artifact dependency cannot own dependency edges."
                    )
            }
            let target: DesignDependencyTarget
            switch targetNode.target {
            case .databaseRevision(let revision, _, _):
                target = .databaseRevision(revision)
            case .artifact(let artifactID):
                target = .artifactContent(artifactID)
            }
            do {
                let entry = try DesignDependencyLockEntry(
                    dependencyID: edge.dependencyID,
                    semanticRole: edge.semanticRole,
                    target: target,
                    requiredSchemas: edge.requiredSchemas,
                    requiredCapabilities: edge.requiredCapabilities,
                    interfaceDigest: edge.interfaceDigest,
                    retentionContractIdentity: edge.retentionContractIdentity
                )
                semanticEdges.append(
                    DesignSemanticDependencyGraphIdentity.Edge(
                        source: source,
                        dependency: entry
                    )
                )
                if source == .root {
                    rootEntries.append(entry)
                }
            } catch {
                throw XcircuiteAgentLoopLineageValidationError
                    .dependencyResolutionInvalid(String(describing: error))
            }
            adjacency[edge.sourceNodeID, default: []].append(edge.targetNodeID)
        }

        var visiting = Set<String>()
        var visited = Set<String>()
        func visit(_ nodeID: String) throws {
            if visited.contains(nodeID) { return }
            guard visiting.insert(nodeID).inserted else {
                throw XcircuiteAgentLoopLineageValidationError
                    .dependencyResolutionInvalid(
                        "The semantic dependency graph contains a cycle."
                    )
            }
            for targetNodeID in adjacency[nodeID, default: []] {
                try visit(targetNodeID)
            }
            visiting.remove(nodeID)
            visited.insert(nodeID)
        }
        try visit(graph.rootNodeID)
        guard visited == Set(nodesByID.keys) else {
            throw XcircuiteAgentLoopLineageValidationError
                .dependencyResolutionInvalid(
                    "The semantic dependency graph contains unreachable nodes."
                )
        }

        do {
            let identity = try DesignSemanticDependencyGraphIdentity(
                nodes: semanticNodes,
                edges: semanticEdges
            )
            let semanticDigest = try DesignSemanticDependencyGraphDigest.root(
                identity,
                using: SHA256ContentDigester()
            )
            let directLock = try DesignDependencyLock(entries: rootEntries)
            let directLockDigest = try DesignDependencyLockDigest.root(
                directLock,
                using: SHA256ContentDigester()
            )
            guard semanticDigest == graph.semanticGraphDigest,
                  directLockDigest == graph.dependencyRootDigest else {
                throw XcircuiteAgentLoopLineageValidationError
                    .dependencyResolutionInvalid(
                        "The semantic graph or direct dependency root digest does not match canonical content."
                    )
            }
        } catch let error as XcircuiteAgentLoopLineageValidationError {
            throw error
        } catch {
            throw XcircuiteAgentLoopLineageValidationError
                .dependencyResolutionInvalid(String(describing: error))
        }
    }

    private func validateDependencyEvidenceBindings(
        graph: ResolvedDesignDependencyGraph,
        evidence: DesignDependencyResolutionEvidence,
        retainedContentArtifacts: [FlowArtifactBinding],
        retainedVerificationArtifacts: [FlowArtifactBinding]
    ) throws {
        let nodesByID = Dictionary(
            uniqueKeysWithValues: graph.nodes.map { ($0.nodeID, $0) }
        )
        for edge in graph.edges {
            guard let sourceNode = nodesByID[edge.sourceNodeID],
                  case .databaseRevision(let sourceRevision, _, _)
                    = sourceNode.target,
                  let targetNode = nodesByID[edge.targetNodeID] else {
                throw XcircuiteAgentLoopLineageValidationError
                    .dependencyResolutionInvalid(
                        "Dependency evidence cannot resolve an exact graph edge."
                    )
            }
            let target: DesignDependencyTarget
            switch targetNode.target {
            case .databaseRevision(let revision, _, _):
                target = .databaseRevision(revision)
            case .artifact(let artifactID):
                target = .artifactContent(artifactID)
            }
            guard evidence.interfaces.contains(where: {
                $0.sourceRevision == sourceRevision
                    && $0.dependencyID == edge.dependencyID
                    && $0.target == target
                    && $0.interfaceDigest == edge.interfaceDigest
            }), evidence.retentions.contains(where: {
                $0.sourceRevision == sourceRevision
                    && $0.dependencyID == edge.dependencyID
                    && $0.target == target
                    && $0.contractIdentity == edge.retentionContractIdentity
            }) else {
                throw XcircuiteAgentLoopLineageValidationError
                    .dependencyResolutionInvalid(
                        "An exact dependency edge lacks matching interface or retention evidence."
                    )
            }
        }

        let graphArtifactIDs = Set(graph.nodes.compactMap { node -> ArtifactID? in
            guard case .artifact(let artifactID) = node.target else {
                return nil
            }
            return artifactID
        })
        guard graphArtifactIDs == Set(evidence.artifacts.map(\.reference.id)) else {
            throw XcircuiteAgentLoopLineageValidationError
                .dependencyResolutionInvalid(
                    "Artifact access evidence does not match the semantic graph."
                )
        }
        let retainedContentByID = Dictionary(
            uniqueKeysWithValues: retainedContentArtifacts.map {
                ($0.reference.id, $0)
            }
        )
        guard retainedContentArtifacts.count == graphArtifactIDs.count,
              evidence.artifacts.allSatisfy({ record in
                  guard let binding = retainedContentByID[record.reference.id]
                  else { return false }
                  return binding.reference == record.reference
                      && binding.availability == record.availability
              }) else {
            throw XcircuiteAgentLoopLineageValidationError
                .dependencyResolutionInvalid(
                    "Exact dependency content is not retained with its verified availability."
                )
        }

        let graphDatabaseRevisions = Set(graph.nodes.compactMap {
            node -> DesignRevisionReference? in
            guard case .databaseRevision(let revision, _, _) = node.target else {
                return nil
            }
            return revision
        })
        let mountedRevisionList: [DesignRevisionReference] = evidence.mounts
            .flatMap { mount in
            guard case .mounted(let revisions, _, _) = mount.outcome else {
                return [] as [DesignRevisionReference]
            }
            return revisions
        }
        let mountedRevisions = Set(mountedRevisionList)
        guard graphDatabaseRevisions == mountedRevisions else {
            throw XcircuiteAgentLoopLineageValidationError
                .dependencyResolutionInvalid(
                    "Mounted exact revisions do not match the semantic graph."
                )
        }

        let expectedVerificationReferences = Set(
            evidence.interfaces.map(\.evidenceReference)
                + evidence.retentions.compactMap { record in
                    guard case .verified(_, let reference) = record.outcome else {
                        return nil
                    }
                    return reference
                }
        )
        let retainedReferences = retainedVerificationArtifacts.map(\.reference)
        guard retainedReferences.count == expectedVerificationReferences.count,
              Set(retainedReferences) == expectedVerificationReferences else {
            throw XcircuiteAgentLoopLineageValidationError
                .dependencyResolutionInvalid(
                    "Dependency verification evidence is not retained exactly once."
                )
        }
    }

    private func validateArtifactInventory(
        _ artifacts: XcircuiteAgentLoopLineage.Artifacts
    ) throws {
        var logicalIDs = Set<String>()
        var availabilityDescriptions = Set<String>()
        for binding in artifacts.all {
            guard logicalIDs.insert(binding.logicalID).inserted else {
                throw XcircuiteAgentLoopLineageValidationError
                    .duplicateArtifactLogicalID(binding.logicalID)
            }
            guard availabilityDescriptions.insert(
                binding.availabilityDescription
            ).inserted else {
                throw XcircuiteAgentLoopLineageValidationError
                    .duplicateArtifactAvailability(binding.availabilityDescription)
            }
        }
    }

    private func validatePlanning(
        _ lineage: XcircuiteAgentLoopLineage
    ) throws {
        guard lineage.planningProblem.runID == lineage.runID,
              lineage.candidatePlan.runID == lineage.runID else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch("runID")
        }
        guard lineage.candidatePlan.problemID == lineage.planningProblem.problemID else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch("problemID")
        }
        guard lineage.planningProblem.sourceRefs.contains(where: {
            $0.artifactID == lineage.artifacts.source.reference.id.description
        }) else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "planningProblem.sourceRefs"
            )
        }
        guard lineage.candidatePlan.sourceProblemRef.artifactID
            == lineage.artifacts.planningProblem.reference.id.description else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "candidatePlan.sourceProblemRef"
            )
        }
        guard lineage.candidatePlan.mutationInputArtifact
            == lineage.artifacts.source else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "candidatePlan.mutationInputArtifact"
            )
        }
        guard lineage.operationRegistration.key == lineage.candidatePlan.operationKey else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch("operationKey")
        }
        guard lineage.operationRegistration.handlerVersion
            == lineage.candidatePlan.handlerVersion else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch("handlerVersion")
        }
        guard operationRegistry.registration(
            for: lineage.candidatePlan.operationKey
        ) == lineage.operationRegistration else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "operationRegistration"
            )
        }
        let readiness = operationRegistry.readiness(
            for: lineage.candidatePlan.operationKey
        )
        guard readiness == .behaviorallyVerified
            || readiness == .productionQualified else {
            throw XcircuiteAgentLoopLineageValidationError
                .operationNotBehaviorallyVerified(lineage.candidatePlan.operationKey)
        }
        do {
            try XcircuiteCandidatePlanValidator(
                operationRegistry: operationRegistry
            ).validate(lineage.candidatePlan)
        } catch {
            throw XcircuiteAgentLoopLineageValidationError.candidatePlanInvalid(
                String(describing: error)
            )
        }
    }

    private func validateMutation(
        _ lineage: XcircuiteAgentLoopLineage
    ) throws {
        let scope = lineage.candidatePlan.editScope
        let mutationPlan = lineage.mutationPlan
        guard mutationPlan.databaseID == scope.databaseID else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "mutationPlan.databaseID"
            )
        }
        guard mutationPlan.baseRevision == scope.baseRevision else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "mutationPlan.baseRevision"
            )
        }
        guard mutationPlan.dependencyRootDigest == scope.dependencyRootDigest else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "mutationPlan.dependencyRootDigest"
            )
        }
        guard mutationPlan.semanticDependencyGraphDigest == scope.semanticGraphDigest else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "mutationPlan.semanticGraphDigest"
            )
        }
        try validateMutationSourceEvidence(lineage)

        let execution = lineage.commitExecution
        guard execution.runID == lineage.runID,
              execution.candidatePlanID == lineage.candidatePlan.planID,
              execution.operationKey == lineage.candidatePlan.operationKey,
              execution.handlerVersion == lineage.candidatePlan.handlerVersion,
              execution.editScope == scope,
              execution.mutationPlanDigest == mutationPlan.planDigest,
              execution.verificationRequirements
                == lineage.candidatePlan.verificationRequirements else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "commitExecution"
            )
        }
        guard case .committed(let receipt) = execution.commitResult else {
            throw XcircuiteAgentLoopLineageValidationError.commitNotCommitted
        }
        guard receipt.operation.databaseID == scope.databaseID,
              receipt.operation.operationID == scope.operationID,
              receipt.operation.authorizationSubjectScopeID
                == lineage.dependencyResolutionEvidence
                    .authorizationSubjectScopeID,
              receipt.requestDigest == execution.requestDigest,
              receipt.planDigest == mutationPlan.planDigest,
              receipt.baseRevision == scope.baseRevision,
              receipt.candidateRevision.databaseID == scope.databaseID,
              receipt.candidateRevision != scope.baseRevision,
              receipt.designSchemaBundleDigest
                == mutationPlan.designSchemaBundleDigest,
              receipt.dependencyRootDigest == scope.dependencyRootDigest,
              receipt.semanticDependencyGraphDigest == scope.semanticGraphDigest else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch("commitReceipt")
        }
        guard let rootNode = lineage.dependencyGraph.nodes.first(where: {
            $0.nodeID == lineage.dependencyGraph.rootNodeID
        }), case .databaseRevision(_, _, let schemaDigest) = rootNode.target,
              schemaDigest == mutationPlan.designSchemaBundleDigest else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "dependencyGraph.rootSchema"
            )
        }
        guard lineage.verificationEvidence.commitReceipt
            == lineage.artifacts.commitExecution.reference else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "verificationEvidence.commitReceipt"
            )
        }
        guard lineage.revisionDiff.fromRevision == scope.baseRevision else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "revisionDiff.fromRevision"
            )
        }
        guard lineage.revisionDiff.toRevision == receipt.candidateRevision else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "revisionDiff.toRevision"
            )
        }
        guard lineage.revisionDiff.resourceReport.facetComparisonCount
                <= lineage.revisionDiff.resourceReport
                    .maximumFacetComparisonCount else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "revisionDiff.resourceReport"
            )
        }
    }

    private func validateMutationSourceEvidence(
        _ lineage: XcircuiteAgentLoopLineage
    ) throws {
        switch lineage.operationRegistration.kind {
        case .mutation:
            guard lineage.importStageResult == nil,
                  lineage.artifacts.importStageEvidence == nil,
                  lineage.artifacts.importStageResult == nil,
                  lineage.artifacts.importStageArtifacts.isEmpty else {
                throw XcircuiteAgentLoopLineageValidationError.mismatch(
                    "importStageResult.unexpected"
                )
            }
            guard lineage.mutationPlan.sourceEvidenceDigest
                    == lineage.candidatePlan.mutationInputArtifact
                        .reference.digest else {
                throw XcircuiteAgentLoopLineageValidationError.mismatch(
                    "mutationPlan.sourceEvidenceDigest"
                )
            }
        case .stageThenImport:
            guard let retained = lineage.importStageResult,
                  lineage.artifacts.importStageEvidence != nil,
                  let artifact = lineage.artifacts.importStageResult else {
                throw XcircuiteAgentLoopLineageValidationError.mismatch(
                    "importStageResult.required"
                )
            }
            let result = retained.result
            guard let registration = operationRegistry
                .stageThenImportRegistration(
                    for: lineage.operationRegistration.key
                ),
                  registration.registration
                    == lineage.operationRegistration,
                  result.stageID == registration.spec.stageID,
                  result.stageID
                    == lineage.candidatePlan.operationKey.operationID,
                  retained.artifact == artifact,
                  result.artifacts
                    == lineage.artifacts.importStageArtifacts else {
                throw XcircuiteAgentLoopLineageValidationError.mismatch(
                    "importStageResult.operation"
                )
            }
            do {
                _ = try XcircuiteRetainedImportStageResult(
                    sourceRunID: retained.sourceRunID,
                    result: result,
                    artifact: artifact
                )
                let expectedDigest = try XcircuiteStageImportEvidenceDigest
                    .digest(for: result)
                guard lineage.mutationPlan.sourceEvidenceDigest
                        == expectedDigest else {
                    throw XcircuiteAgentLoopLineageValidationError.mismatch(
                        "mutationPlan.sourceEvidenceDigest"
                    )
                }
            } catch let error as XcircuiteAgentLoopLineageValidationError {
                throw error
            } catch {
                throw XcircuiteAgentLoopLineageValidationError
                    .verificationInvalid(String(describing: error))
            }
        case .stage, .policy:
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "operationRegistration.kind"
            )
        }
    }

    private func validateVerification(
        _ lineage: XcircuiteAgentLoopLineage
    ) throws {
        guard case .committed(let receipt) = lineage.commitExecution.commitResult else {
            throw XcircuiteAgentLoopLineageValidationError.commitNotCommitted
        }
        let evidence = lineage.verificationEvidence
        guard evidence.runID == lineage.runID,
              evidence.baseRevision == lineage.candidatePlan.editScope.baseRevision,
              evidence.candidateRevision == receipt.candidateRevision,
              evidence.semanticGraphDigest
                == lineage.candidatePlan.editScope.semanticGraphDigest,
              evidence.resolutionEvidenceDigest
                == lineage.candidatePlan.editScope.resolutionEvidenceDigest,
              evidence.mutationPlanDigest == lineage.mutationPlan.planDigest else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "verificationEvidence"
            )
        }
        let requiredStageIDs = Set(
            lineage.candidatePlan.verificationRequirements.compactMap { requirement in
                requirement.kind == .flowStage ? requirement.stageID : nil
            }
        )
        do {
            try FlowCandidateEvidenceBindingValidator().validate(
                evidence,
                requiredStageIDs: requiredStageIDs
            )
        } catch {
            throw XcircuiteAgentLoopLineageValidationError.verificationInvalid(
                String(describing: error)
            )
        }
        guard !evidence.stageEvidence.isEmpty,
              evidence.stageEvidence.allSatisfy({ $0.status == .succeeded }) else {
            throw XcircuiteAgentLoopLineageValidationError.verificationInvalid(
                "Every retained stage result must have succeeded."
            )
        }
        let retainedVerificationReferences = lineage.artifacts.verificationArtifacts
            .map(\.reference)
        let expectedVerificationReferences = evidence.stageEvidence.flatMap {
            [$0.result] + $0.rawEvidence
        }
        guard !retainedVerificationReferences.isEmpty,
              retainedVerificationReferences.count
                == Set(expectedVerificationReferences).count,
              Set(retainedVerificationReferences)
                == Set(expectedVerificationReferences) else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "verificationArtifacts"
            )
        }
    }

    private func validatePromotion(
        _ lineage: XcircuiteAgentLoopLineage
    ) throws {
        let evidence = lineage.verificationEvidence
        let decision = lineage.promotionDecision
        let authorization = lineage.promotionAuthorization
        let promotion = lineage.promotionRecord
        let approvalArtifacts = lineage.artifacts.approvalArtifacts
        let approvals = approvalArtifacts.map(\.reference)
        guard !approvals.isEmpty, Set(approvals) == Set(decision.approvals) else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "promotionDecision.approvals"
            )
        }
        guard decision.runID == lineage.runID,
              decision.candidateRevision == evidence.candidateRevision,
              decision.semanticGraphDigest == evidence.semanticGraphDigest,
              decision.evidenceBindingDigest == evidence.bindingDigest,
              decision.designDiff == lineage.artifacts.revisionDiff.reference else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "promotionDecision"
            )
        }
        let request = FlowCandidatePromotionRequest(
            evidenceBinding: evidence,
            evidenceBindingArtifact: lineage.artifacts.verificationEvidence,
            designDiffArtifact: lineage.artifacts.revisionDiff,
            approvalArtifacts: approvalArtifacts,
            targetReferenceName: authorization.targetReferenceName,
            expectedGeneration: authorization.expectedGeneration,
            expectedRevision: authorization.expectedRevision
        )
        do {
            try FlowCandidatePromotionAuthorizationValidator().validate(
                authorization,
                decision: decision,
                request: request,
                at: promotion.recordedAt
            )
        } catch {
            throw XcircuiteAgentLoopLineageValidationError.promotionInvalid(
                String(describing: error)
            )
        }
        guard promotion.runID == lineage.runID,
              promotion.authorization == authorization,
              promotion.operation.databaseID == authorization.databaseID else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "promotionRecord"
            )
        }
        let promotionName: DesignReferenceName
        let expectedRequestDigest: ContentDigest
        do {
            promotionName = try DesignReferenceName(
                rawValue: authorization.targetReferenceName
            )
            expectedRequestDigest = try DesignReferenceUpdateDigest.request(
                operationID: promotion.operation.operationID,
                name: promotionName,
                expectedGeneration: authorization.expectedGeneration,
                expectedRevision: authorization.expectedRevision,
                desiredRevision: authorization.desiredRevision,
                using: SHA256ContentDigester()
            )
        } catch {
            throw XcircuiteAgentLoopLineageValidationError.promotionInvalid(
                String(describing: error)
            )
        }
        guard promotion.requestDigest == expectedRequestDigest else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "promotionRecord.requestDigest"
            )
        }
        switch promotion.initialResult {
        case .applied(let initialReceipt):
            guard promotion.reconciliationCheckCount == 0,
                  promotion.status == .applied(initialReceipt) else {
                throw XcircuiteAgentLoopLineageValidationError.mismatch(
                    "promotionRecord.initialResult"
                )
            }
        case .rejected(let initialRejection):
            guard promotion.reconciliationCheckCount == 0,
                  promotion.status == .rejected(initialRejection) else {
                throw XcircuiteAgentLoopLineageValidationError.mismatch(
                    "promotionRecord.initialResult"
                )
            }
        case .outcomeUnknown(let unknown):
            guard promotion.reconciliationCheckCount > 0,
                  unknown.operation == promotion.operation,
                  unknown.requestDigest == promotion.requestDigest else {
                throw XcircuiteAgentLoopLineageValidationError.mismatch(
                    "promotionRecord.initialResult"
                )
            }
        }
        guard case .applied(let receipt) = promotion.status else {
            throw XcircuiteAgentLoopLineageValidationError.promotionNotApplied
        }
        guard receipt.operation == promotion.operation,
              receipt.name == promotionName,
              receipt.previousRevision == authorization.expectedRevision,
              receipt.currentRevision == authorization.desiredRevision,
              authorization.expectedGeneration < UInt64.max,
              receipt.generation == authorization.expectedGeneration + 1 else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "promotionReceipt"
            )
        }
    }

    private func validateRelease(
        _ lineage: XcircuiteAgentLoopLineage
    ) throws {
        do {
            try DefaultReleaseExactBundleValidator().validate(lineage.releaseBundle)
        } catch {
            throw XcircuiteAgentLoopLineageValidationError.releaseInvalid(
                String(describing: error)
            )
        }
        let bundle = lineage.releaseBundle
        guard bundle.semanticDependencyGraphDigest
            == lineage.verificationEvidence.semanticGraphDigest else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "releaseBundle.semanticDependencyGraphDigest"
            )
        }
        guard bundle.databaseRevisions.contains(where: {
            $0.revision == lineage.verificationEvidence.candidateRevision
        }) else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "releaseBundle.candidateRevision"
            )
        }
        let retainedContent = Set(bundle.contentIdentities)
        let releaseApprovalIdentities = Set(
            lineage.artifacts.releaseApprovalArtifacts.map(\.reference.id)
        )
        let qualificationIdentities = Set(
            lineage.artifacts.qualificationRecords.map(\.reference.id)
        )
        guard !releaseApprovalIdentities.isEmpty,
              !qualificationIdentities.isEmpty,
              Set(bundle.approvalContentIdentities) == releaseApprovalIdentities,
              Set(bundle.qualificationContentIdentities)
                == qualificationIdentities else {
            throw XcircuiteAgentLoopLineageValidationError.mismatch(
                "releaseBundle.policyEvidence"
            )
        }
        let requiredContent = [
            lineage.verificationEvidence.commitReceipt,
            lineage.artifacts.revisionDiff.reference,
        ]
            + [lineage.artifacts.importStageEvidence?.reference]
                .compactMap { $0 }
            + [lineage.artifacts.importStageResult?.reference]
                .compactMap { $0 }
            + lineage.artifacts.importStageArtifacts.map(\.reference)
            + [
                lineage.artifacts.dependencyGraph.reference,
                lineage.artifacts.dependencyResolutionEvidence.reference,
            ]
            + lineage.verificationEvidence.stageEvidence.flatMap {
                [$0.result] + $0.rawEvidence
            }
            + lineage.promotionDecision.approvals
            + lineage.artifacts.releaseApprovalArtifacts.map(\.reference)
            + lineage.artifacts.qualificationRecords.map(\.reference)
            + lineage.artifacts.qualificationEvidenceArtifacts.map(\.reference)
            + lineage.dependencyResolutionEvidence.artifacts.map(\.reference)
            + lineage.artifacts.dependencyVerificationArtifacts.map(\.reference)
        for reference in requiredContent
            where !retainedContent.contains(reference.id) {
            throw XcircuiteAgentLoopLineageValidationError
                .releaseContentMissing(reference.id)
        }
    }
}
