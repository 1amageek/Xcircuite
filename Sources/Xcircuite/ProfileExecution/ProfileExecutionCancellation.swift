import DesignFlowKernel
import Foundation

struct ProfileExecutionCancellation {
    func execute<Value: Sendable>(context: FlowExecutionContext,
        operation: @escaping @Sendable () async throws -> Value) async throws -> Value {
        try await withThrowingTaskGroup(of: Value?.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                while !Task.isCancelled {
                    try await context.checkCancellation()
                    try await Task.sleep(for: .milliseconds(25))
                }
                return nil
            }
            do {
                while let result = try await group.next() {
                    if let result { group.cancelAll(); return result }
                }
                throw CancellationError()
            } catch {
                group.cancelAll()
                throw error
            }
        }
    }
}
