import Foundation

/// What the subscriptions feed shows.
public enum FeedFilter: Hashable, Sendable {
    case all
    case favorites
    case channel(String)

    /// This filter, or `.all` once nothing is left for it: the last favorite was unmarked, or the
    /// channel is no longer subscribed. `favorites` holds subscribed channels only.
    public func available(channels: Set<String>, favorites: Set<String>) -> FeedFilter {
        switch self {
        case .all: .all
        case .favorites: favorites.isEmpty ? .all : self
        case let .channel(id): channels.contains(id) ? self : .all
        }
    }
}

public extension FeedFilter {
    /// Whether watched videos are left out: Favorites has its own switch, everything else follows the
    /// general setting.
    func hidesWatched(general: Bool, inFavorites: Bool) -> Bool {
        self == .favorites ? inFavorites : general
    }
}

/// Text form for `@AppStorage`, so the filter is remembered on this device.
extension FeedFilter: RawRepresentable {
    private static let channelPrefix = "channel:"

    public init?(rawValue: String) {
        switch rawValue {
        case "all":
            self = .all
        case "favorites":
            self = .favorites
        default:
            let id = rawValue.dropFirst(Self.channelPrefix.count)
            guard rawValue.hasPrefix(Self.channelPrefix), !id.isEmpty else { return nil }
            self = .channel(String(id))
        }
    }

    public var rawValue: String {
        switch self {
        case .all: "all"
        case .favorites: "favorites"
        case let .channel(id): Self.channelPrefix + id
        }
    }
}

public extension FeedSnapshot {
    /// The videos to list for a filter, newest first. Favorites come from every kept upload, not from
    /// the newest `FeedService.limit`, so favorites that post rarely are included.
    func videos(for filter: FeedFilter, favorites: Set<String>) -> [VideoSummary] {
        switch filter {
        case .all: videos(from: nil)
        case .favorites: items.filter { $0.channel.map { favorites.contains($0.id) } ?? false }
        case let .channel(id): videos(from: id)
        }
    }
}
