import CircuiteFoundation
import DesignFlowKernel

public struct XcircuiteSymbolicPlannerSolverFamilyPromotionResult: Codable, Sendable, Hashable {
    public var promotion: XcircuiteSymbolicPlannerSolverFamilyPromotion
    public var promotionArtifact: FlowArtifactBinding

    public init(
        promotion: XcircuiteSymbolicPlannerSolverFamilyPromotion,
        promotionArtifact: FlowArtifactBinding
    ) {
        self.promotion = promotion
        self.promotionArtifact = promotionArtifact
    }
}
