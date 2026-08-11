import CircuiteFoundation
import CircuiteFoundationCrypto
import CircuiteFoundationFileSystem
import DesignFlowKernel
import Foundation

struct XcircuiteWorkspaceArtifactReader: Sendable {
    let projectRoot: URL
    let rootID: ArtifactRootID
    let budget: ArtifactAccessBudget

    init(projectRoot: URL, rootID: ArtifactRootID) {
        self.projectRoot = projectRoot.standardizedFileURL
        self.rootID = rootID
        do {
            self.budget = try ArtifactAccessBudget(
                maximumPageByteCount: 1_048_576,
                maximumTotalByteCount: 1_073_741_824,
                maximumPageCount: 1_024,
                maximumWorkUnitCount: 4_096,
                maximumDurationNanoseconds: 60_000_000_000
            )
        } catch {
            preconditionFailure("The static Xcircuite artifact read budget is invalid: \(error)")
        }
    }

    func data(for binding: FlowArtifactBinding) async throws -> Data {
        let access = try ArtifactRootCapability(
            rootID: rootID,
            directoryURL: projectRoot,
            digester: SHA256ContentDigester()
        )
        do {
            let result = try await read(binding, access: access)
            _ = try await access.close().wait()
            return result
        } catch let primaryError {
            do {
                _ = try await access.close().wait()
            } catch let closeError {
                throw XcircuiteWorkspaceStoreError.readFailed(
                    "read failed: \(primaryError); access close failed: \(closeError)"
                )
            }
            throw primaryError
        }
    }

    private func read(
        _ binding: FlowArtifactBinding,
        access: ArtifactRootCapability
    ) async throws -> Data {
        let intent = try ArtifactAccessIntent(
            expectedReference: binding.reference,
            availability: binding.availability,
            operation: .read,
            budget: budget
        )
        let session = try await access.open(intent)
        do {
            var result = Data()
            guard binding.reference.byteCount <= UInt64(Int.max) else {
                throw XcircuiteWorkspaceStoreError.readFailed(
                    "artifact exceeds the process address space"
                )
            }
            result.reserveCapacity(Int(binding.reference.byteCount))
            var offset: UInt64 = 0
            while true {
                let page = try await session.readPage(
                    ArtifactReadPageRequest(
                        offset: offset,
                        maximumByteCount: budget.maximumPageByteCount
                    )
                )
                page.bytes.withUnsafeBytes { bytes in
                    result.append(contentsOf: bytes)
                }
                offset = page.cumulativeByteCount
                if page.completion == .complete {
                    break
                }
            }
            _ = try await session.close().wait()
            return result
        } catch let primaryError {
            do {
                _ = try await session.close().wait()
            } catch let closeError {
                throw XcircuiteWorkspaceStoreError.readFailed(
                    "read failed: \(primaryError); session close failed: \(closeError)"
                )
            }
            throw primaryError
        }
    }
}
