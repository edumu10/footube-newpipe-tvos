import Foundation

/// What the subscriptions feed shows.
public enum FeedFilter: Hashable, Sendable {
    case all
    case favorites
    /// By `ChannelGroup.id`.
    case group(String)
    case channel(String)

    /// This filter, or `.all` once nothing is left for it: the last favorite was unmarked, the group was
    /// deleted, or the channel is no longer subscribed. `favorites` holds subscribed channels only,
    /// `groups` the IDs of the groups.
    public func available(channels: Set<String>, favorites: Set<String>, groups: Set<String> = []) -> FeedFilter {
        switch self {
        case .all: .all
        case .favorites: favorites.isEmpty ? .all : self
        case let .group(id): groups.contains(id) ? self : .all
        case let .channel(id): channels.contains(id) ? self : .all
        }
    }
}

public extension FeedFilter {
    /// Whether watched videos are left out: the general setting, unless the button in Favorites chose
    /// something else for that filter (`inFavorites`; nil until then).
    func hidesWatched(general: Bool, inFavorites: Bool?) -> Bool {
        self == .favorites ? inFavorites ?? general : general
    }
}

/// Text form for `@AppStorage`, so the filter is remembered on this device.
extension FeedFilter: RawRepresentable {
    private static let groupPrefix = "group:"
    private static let channelPrefix = "channel:"

    public init?(rawValue: String) {
        switch rawValue {
        case "all":
            self = .all
        case "favorites":
            self = .favorites
        default:
            if let id = Self.id(in: rawValue, after: Self.groupPrefix) {
                self = .group(id)
            } else if let id = Self.id(in: rawValue, after: Self.channelPrefix) {
                self = .channel(id)
            } else {
                return nil
            }
        }
    }

    private static func id(in text: String, after prefix: String) -> String? {
        guard text.hasPrefix(prefix), text != prefix else { return nil }
        return String(text.dropFirst(prefix.count))
    }

    public var rawValue: String {
        switch self {
        case .all: "all"
        case .favorites: "favorites"
        case let .group(id): Self.groupPrefix + id
        case let .channel(id): Self.channelPrefix + id
        }
    }
}

public extension FeedSnapshot {
    /// The videos to list for a filter, newest first. Favorites and groups come from every kept upload, not from
    /// the newest `FeedService.limit`, so channels that post rarely are included.
    func videos(for filter: FeedFilter, favorites: Set<String>, groups: [ChannelGroup] = []) -> [VideoSummary] {
        switch filter {
        case .all: videos(from: nil)
        case .favorites: videos(fromAnyOf: favorites)
        case let .group(id): videos(fromAnyOf: groups.first { $0.id == id }?.channels ?? [])
        case let .channel(id): videos(from: id)
        }
    }

    private func videos(fromAnyOf channels: Set<String>) -> [VideoSummary] {
        items.filter { $0.channel.map { channels.contains($0.id) } ?? false }
    }
}
