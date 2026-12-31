import Foundation

/// A backup of everything the user keeps in FooTube, as one JSON file: NewPipe's `subscriptions.json`
/// (`SubscriptionBackup`) plus a `footube` object with the rest, so NewPipe and earlier FooTube versions
/// can still read the channels in it.
///
/// Restoring merges: nothing saved on the device is removed, also not to make room in a full list. Only
/// settings are replaced. Not in the file: the sync server's address and token, and recent searches.
public struct AppBackup {
    /// The newest `footube` format this build reads and writes.
    public static let format = 1

    /// What restoring a file did.
    public struct Result: Hashable, Sendable {
        /// The file's channels, whether they were new or not.
        public let channels: [SubscriptionBackup.ImportedChannel]
        /// Entries of `subscriptions` that aren't usable channels, see `SubscriptionBackup.ParseResult`.
        public let skipped: Int
        /// Videos added to the lists and the history; nil if the file only has subscriptions.
        public let videos: Int?
        /// Videos not added because their list is full.
        public let leftOut: Int
    }

    /// Videos added to one list, and those that didn't fit.
    struct Added {
        var count = 0
        var leftOut = 0
    }

    struct SavedVideo: Codable {
        let video: VideoSummary
        let addedAt: Date
    }

    private struct File: Codable {
        let app_version: String?
        let app_version_int: Int?
        let subscriptions: [SubscriptionBackup.Entry]
        let footube: Contents
    }

    private struct Contents: Codable {
        let format: Int
        /// Channel IDs in the user's order.
        let favoriteChannels: [String]
        let groups: [ChannelGroup]
        let favoriteVideos: [VideoSummary]
        let watchLater: [SavedVideo]
        let queue: [VideoSummary]
        let history: [WatchEntry]
        /// By video ID, see `ContinueWatching.removed`.
        let removedFromContinueWatching: [String: Date]
        /// By category, see `SkipSettingsDocument`.
        let skipSettings: [String: String]
        /// By channel ID.
        let channelSpeeds: [String: Double]
        let preferences: DevicePreference.Values
    }

    private struct Header: Decodable {
        struct Contents: Decodable {
            let format: Int
        }

        let footube: Contents?
    }

    private let subscriptions: SubscriptionStore
    private let defaults: UserDefaults
    private let now: @Sendable () -> Date

    /// The other lists and the settings are those next to `subscriptions`, in the same `UserDefaults`.
    public init(_ subscriptions: SubscriptionStore) {
        self.subscriptions = subscriptions
        defaults = subscriptions.defaults
        now = subscriptions.now
    }

    public func export() throws -> Data {
        let list = SubscriptionBackup.file(subscriptions.channels())
        let favorites = subscriptions.favorites()
        let removed = ContinueWatching(defaults: defaults).removed().map { ($0.key.rawValue, $0.value) }
        let contents = Contents(
            format: Self.format,
            favoriteChannels: FavoriteChannels(defaults: defaults).ordered().filter(favorites.contains),
            groups: ChannelGroups(defaults: defaults).groups(),
            favoriteVideos: FavoriteVideos(defaults: defaults).videos(),
            watchLater: WatchLaterStore(defaults: defaults).document().entries
                .filter { $0.removedAt == nil }
                .map { SavedVideo(video: $0.video, addedAt: $0.addedAt) },
            queue: PlaybackQueue(defaults: defaults).videos(),
            history: WatchHistory(defaults: defaults).entries(),
            removedFromContinueWatching: Dictionary(uniqueKeysWithValues: removed),
            skipSettings: SkipSettingsStore(defaults: defaults).document().overrides,
            channelSpeeds: ChannelSpeeds(defaults: defaults).stored(),
            preferences: DevicePreference.values(in: defaults),
        )
        return try SyncCoding.canonical(File(
            app_version: list.app_version,
            app_version_int: list.app_version_int,
            subscriptions: list.subscriptions,
            footube: contents,
        ))
    }

    /// Restores a file of `export`, or imports the channels of a NewPipe-compatible one. The whole file is
    /// read before anything is saved, so an unreadable one changes nothing.
    public func restore(_ data: Data) throws -> Result {
        let contents = try Self.contents(of: data)
        let imported = try subscriptions.importBackupJSON(data)
        guard let contents else {
            return Result(channels: imported.channels, skipped: imported.skipped, videos: nil, leftOut: 0)
        }

        try subscriptions.addFavorites(Set(contents.favoriteChannels))
        FavoriteChannels(defaults: defaults).restore(contents.favoriteChannels.filter(subscriptions.favorites().contains))
        try ChannelGroups(defaults: defaults).restore(contents.groups)
        let added = try [
            FavoriteVideos(defaults: defaults).restore(contents.favoriteVideos),
            WatchLaterStore(defaults: defaults, now: now).restore(contents.watchLater),
            PlaybackQueue(defaults: defaults).restore(contents.queue),
            WatchHistory(defaults: defaults, now: now).restore(contents.history),
        ]
        ContinueWatching(defaults: defaults).restore(contents.removedFromContinueWatching)
        try SkipSettingsStore(defaults: defaults, now: now).restore(contents.skipSettings)
        ChannelSpeeds(defaults: defaults).restore(contents.channelSpeeds)
        DevicePreference.set(contents.preferences, in: defaults)
        return Result(
            channels: imported.channels,
            skipped: imported.skipped,
            videos: added.reduce(0) { $0 + $1.count },
            leftOut: added.reduce(0) { $0 + $1.leftOut },
        )
    }

    /// The `footube` object, nil if the file has none.
    private static func contents(of data: Data) throws -> Contents? {
        guard data.count <= SubscriptionBackup.maxBytes else { throw SubscriptionBackup.Failure.tooLarge(bytes: data.count) }
        do {
            guard let header = try JSONDecoder().decode(Header.self, from: data).footube else { return nil }
            guard header.format <= format else { throw SubscriptionBackup.Failure.newerFormat(header.format) }
            return try SyncCoding.decoder().decode(File.self, from: data).footube
        } catch let error as DecodingError {
            throw SubscriptionBackup.Failure.unreadable(detail: String(describing: error))
        }
    }

    /// `current` followed by the videos of `backup` it doesn't have, at most `limit`.
    static func adding(_ backup: [VideoSummary], to current: [VideoSummary], limit: Int) -> (videos: [VideoSummary], added: Added) {
        let missing = current.appendingUnique(backup).dropFirst(current.count)
        let fitting = missing.prefix(max(limit - current.count, 0))
        return (current + fitting, Added(count: fitting.count, leftOut: missing.count - fitting.count))
    }
}
