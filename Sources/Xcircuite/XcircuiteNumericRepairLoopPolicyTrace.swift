import Foundation
import CircuiteFoundation
import DesignFlowKernel

public struct XcircuiteNumericRepairLoopPolicyTrace: Codable, Sendable, Hashable {
    public var schemaVersion: Int
    public var iterationIndex: Int
    public var calibrationPolicy: String
    public var baseCandidateStrategy: String
    public var selectedCandidateStrategy: String
    public var usesCalibrationArtifacts: Bool
    public var sourceIterationIndexes: [Int]
    public var metricThresholdProfileArtifact: FlowArtifactBinding?
    public var costCalibrationArtifact: FlowArtifactBinding?
    public var paretoCandidatesArtifact: FlowArtifactBinding?
    public var improvementLoopArtifact: FlowArtifactBinding?
    public var reasonCodes: [String]
    public var diagnostics: [String]

    public init(
        schemaVersion: Int = 1,
        iterationIndex: Int,
        calibrationPolicy: String,
        baseCandidateStrategy: String,
        selectedCandidateStrategy: String,
        usesCalibrationArtifacts: Bool,
        sourceIterationIndexes: [Int] = [],
        metricThresholdProfileArtifact: FlowArtifactBinding? = nil,
        costCalibrationArtifact: FlowArtifactBinding? = nil,
        paretoCandidatesArtifact: FlowArtifactBinding? = nil,
        improvementLoopArtifact: FlowArtifactBinding? = nil,
        reasonCodes: [String] = [],
        diagnostics: [String] = []
    ) {
        self.schemaVersion = schemaVersion
        self.iterationIndex = iterationIndex
        self.calibrationPolicy = calibrationPolicy
        self.baseCandidateStrategy = baseCandidateStrategy
        self.selectedCandidateStrategy = selectedCandidateStrategy
        self.usesCalibrationArtifacts = usesCalibrationArtifacts
        self.sourceIterationIndexes = sourceIterationIndexes
        self.metricThresholdProfileArtifact = metricThresholdProfileArtifact
        self.costCalibrationArtifact = costCalibrationArtifact
        self.paretoCandidatesArtifact = paretoCandidatesArtifact
        self.improvementLoopArtifact = improvementLoopArtifact
        self.reasonCodes = reasonCodes
        self.diagnostics = diagnostics
    }
}
