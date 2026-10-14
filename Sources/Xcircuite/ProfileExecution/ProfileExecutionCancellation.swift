import DesignFlowKernel
import Foundation

struct ProfileExecutionCancellation {
    func execute<Value: Sendable>(context: FlowExecutionContext,
        onCancel: @escaping @Sendable () -> Void = {},
        operation: @escaping @Sendable () async throws -> Value) async throws -> Value {
        try await FlowExecutionCancellationProbe.withControl(runID: context.runID,
            projectRoot: context.xcircuiteProjectRoot()) { control in
            if try await FlowExecutionCancellationProbe.cancellationCheck(control: control)() {
                onCancel()
                throw CancellationError()
            }
            try Task.checkCancellation()
            return try await withThrowingTaskGroup(of: Value?.self) { group in
                group.addTask {
                    try await withTaskCancellationHandler { try await operation() } onCancel: { onCancel() }
                }
                group.addTask {
                    let check = FlowExecutionCancellationProbe.cancellationCheck(control: control)
                    while !Task.isCancelled {
                        if try await check() {
                            onCancel()
                            throw CancellationError()
                        }
                        try await Task.sleep(for: .milliseconds(25))
                    }
                    return nil
                }
                do {
                    while let result = try await group.next() {
                        if let result {
                            if try await FlowExecutionCancellationProbe.cancellationCheck(control: control)() {
                                onCancel()
                                throw CancellationError()
                            }
                            try Task.checkCancellation()
                            group.cancelAll()
                            return result
                        }
                    }
                    throw CancellationError()
                } catch {
                    onCancel()
                    group.cancelAll()
                    if try await FlowExecutionCancellationProbe.cancellationCheck(control: control)() {
                        throw CancellationError()
                    }
                    throw error
                }
            }
        }
    }

}
