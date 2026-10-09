import Foundation
import PDKDesignDatabaseRuntimeAdapter

public struct PDKProfileReadPolicy: Sendable, Hashable, Codable {
    public let maximumPageCount: Int
    public let pageFetchLimit: Int
    public init(maximumPageCount: Int = 1024, pageFetchLimit: Int = 64) {
        self.maximumPageCount = maximumPageCount; self.pageFetchLimit = pageFetchLimit
    }
    func budget() throws -> PDKDatabaseReadBudget {
        try .init(maximumPageCount: maximumPageCount, pageFetchLimit: pageFetchLimit)
    }
}
