import Foundation
import LogicDesignDatabaseRuntimeAdapter
import LogicEngineCore
import LogicEngineRuntime
import LogicKernelCore

/// Host replay ceilings are operational policy, independent of proof authority.
public enum XcircuiteActualCellDatabaseLoaderFactory {
    public static var defaultLimits: LogicRuntimeLimits {
        .init(kernelMaximums: Dictionary(uniqueKeysWithValues:
            LogicResource.allCases.map { ($0.rawValue, UInt64(1_000_000_000)) }),
            maximumInputBytes: 134_217_728, maximumOutputBytes: 134_217_728,
            timeoutNanoseconds: 30_000_000_000, maximumTokens: 1_000_000,
            maximumTableEntries: 100_000, maximumNesting: 256,
            maximumCutInputs: 8, maximumCellInputs: 16, maximumCutsPerNode: 256,
            firstLibraryEntityID: 100_000, firstMappedEntityID: 1_000_000)
    }

    public static func make(projectRoot: URL, limits: LogicRuntimeLimits = defaultLimits)
        throws -> any LogicActualCellDatabaseLoading {
        _ = try limits.kernelLimits()
        return NativeLogicActualCellDatabaseLoader(loader: NativeLogicSynthesisEngine(
            artifactStore: FileSystemLogicArtifactStore(rootDirectory: projectRoot)), limits: limits)
    }
}
