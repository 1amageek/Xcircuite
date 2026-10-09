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

struct ProfileAuthoritylessReader: XcircuiteMutationInputReading {
    let bytes: [UInt8]
    func readMutationInput(_ binding: FlowArtifactBinding, maximumByteCount: UInt64) async throws -> [UInt8] {
        guard UInt64(bytes.count) <= maximumByteCount else { throw ProfileExecutionError.invalidRequest("fixture byte budget") }
        return bytes
    }
}
