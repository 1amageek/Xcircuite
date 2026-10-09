import CircuiteFoundation
import DesignFlowKernel
import Foundation
import PDKCore
import PDKProfileAdmission
import PDKSourceCapture

struct ProfileMutationInputReader: XcircuiteMutationInputReading {
    let root: URL
    func readMutationInput(_ binding: FlowArtifactBinding, maximumByteCount: UInt64) async throws -> [UInt8] {
        let ceiling = min(maximumByteCount, ProfileExecutionRequestLoading.maximumRequestBytes)
        guard ceiling > 0, binding.reference.byteCount <= ceiling, binding.format == .json else {
            throw ProfileExecutionError.invalidRequest("canonical profile request ceiling/format")
        }
        let resources = LocalPDKAdmissionResources(budget: try .init(limits: Dictionary(uniqueKeysWithValues:
            PDKAdmissionResourceDimension.allCases.map { ($0, ceiling * 64) }), maximumElapsedNanoseconds: 30000000000))
        defer { resources.close() }
        let capture = try await LocalPDKBoundedSourceCapturer().capture(reference: binding.reference, rootURL: root,
            rootID: ArtifactRootID(rawValue: "xcircuite-project"), relativePath: binding.requireLocalRelativePath(),
            budget: .init(maximumPageByteCount: min(4096, ceiling), maximumTotalByteCount: ceiling,
                maximumPageCount: ceiling / 4096 + 1, maximumWorkUnitCount: ceiling * 64, maximumDurationNanoseconds: 30000000000),
            resources: resources)
        let reservation = try resources.reserve(.init(dimension: .temporaryBytes, amount: max(1, capture.byteCount)))
        let bytes = capture.withBytes { $0.withUnsafeBufferPointer { Array($0) } }
        withExtendedLifetime(reservation) {}
        return bytes
    }
}
