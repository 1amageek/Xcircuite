public struct XcircuiteDesignExportBudget: Codable, Sendable, Hashable {
    public static let defaultMaximumPageCount = 4_096
    public static let defaultPageFetchLimit = 64

    public let maximumPageCount: Int
    public let pageFetchLimit: Int

    public init(
        maximumPageCount: Int = Self.defaultMaximumPageCount,
        pageFetchLimit: Int = Self.defaultPageFetchLimit
    ) throws(XcircuiteDesignExportBudgetError) {
        guard maximumPageCount > 0,
              pageFetchLimit > 0,
              pageFetchLimit <= maximumPageCount else {
            throw .invalidLimits(
                maximumPageCount: maximumPageCount,
                pageFetchLimit: pageFetchLimit
            )
        }
        self.maximumPageCount = maximumPageCount
        self.pageFetchLimit = pageFetchLimit
    }

    private enum CodingKeys: String, CodingKey {
        case maximumPageCount
        case pageFetchLimit
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let maximumPageCount = try container.decode(
            Int.self,
            forKey: .maximumPageCount
        )
        let pageFetchLimit = try container.decode(
            Int.self,
            forKey: .pageFetchLimit
        )
        do {
            try self.init(
                maximumPageCount: maximumPageCount,
                pageFetchLimit: pageFetchLimit
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .maximumPageCount,
                in: container,
                debugDescription: String(describing: error)
            )
        }
    }
}

public enum XcircuiteDesignExportBudgetError: Error, Sendable, Hashable {
    case invalidLimits(maximumPageCount: Int, pageFetchLimit: Int)
}
