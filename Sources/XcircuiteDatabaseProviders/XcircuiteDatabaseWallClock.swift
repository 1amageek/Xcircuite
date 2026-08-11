import Database
import Foundation

public struct XcircuiteDatabaseWallClock: WallClock {
    public init() {}

    public var now: Timestamp {
        Timestamp(secondsSinceUnixEpoch: Int64(Date().timeIntervalSince1970))
    }
}
