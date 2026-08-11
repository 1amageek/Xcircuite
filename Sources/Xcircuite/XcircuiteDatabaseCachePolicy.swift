public enum XcircuiteDatabaseCachePolicy:
    String,
    Sendable,
    Hashable,
    Codable
{
    /// The provider must be reachable. Cached availability is not admitted.
    case providerOnly

    /// An identity-verified cache may satisfy availability without changing semantics.
    case verifiedCacheAllowed

    /// Only an identity-verified cache may be used. A cache miss is an explicit failure.
    case verifiedCacheOnly
}
