/// Publication failure preserves both failures without claiming a retained artifact.
public struct ProfileFailurePublicationError: Error, Sendable, Equatable {
    public let primary: ProfileExecutionFailure
    public let publication: ProfileExecutionFailure
}
