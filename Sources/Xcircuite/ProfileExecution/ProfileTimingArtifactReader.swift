import CircuiteFoundation
import Foundation
import TimingCore

struct ProfileTimingArtifactReader: TimingArtifactReading {
    let data: [ArtifactReference: Data]
    func read(_ artifact: TimingArtifactBinding) async throws -> Data {
        guard let bytes = data[artifact.reference] else { throw ProfileExecutionError.preparationMismatch("uncaptured timing input") }
        return bytes
    }
}
