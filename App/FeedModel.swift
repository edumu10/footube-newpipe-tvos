import FooTubeCore
import Foundation
import Observation

/// Subscriptions feed: shows the cached snapshot instantly, then refreshes from YouTube.
@MainActor
@Observable
final class FeedModel {
    /// Automatic refreshes (tab appear) are skipped when the feed is newer than this.
    static let freshness: Duration = .seconds(600)

    private(set) var snapshot: FeedSnapshot?
    /// Recent uploads in `snapshot`, for the mark of channels with something new.
    private(set) var newVideos: NewVideos
    private(set) var isRefreshing = false
    private(set) var lastError: String?

    /// Avatars seen during a refresh, by channel ID (`SubscriptionsModel` keeps the missing ones).
    @ObservationIgnored var onAvatars: (@MainActor ([String: URL]) -> Void)?

    private let service: FeedService
    private let cache: FeedCache
    /// Channel IDs the current snapshot was built from. A set: reordering (favorites) needs no refresh.
    private var snapshotChannels: Set<String>?
    /// Latest subscriptions requested while a refresh was running.
    private var queued: [Subscription]?

    init(service: FeedService, cache: FeedCache) {
        self.service = service
        self.cache = cache
        let cached = cache.load()
        snapshot = cached
        newVideos = NewVideos(cached)
    }

    private func show(_ snapshot: FeedSnapshot?) {
        self.snapshot = snapshot
        newVideos = NewVideos(snapshot)
    }

    /// Refreshes unless the snapshot already covers these channels and is fresh. `force` ignores
    /// freshness (Refresh button). A request arriving mid-refresh runs once the current one ends.
    func refresh(_ subscriptions: [Subscription], force: Bool = false) async {
        let ids = Set(subscriptions.map(\.id))
        if !force, ids == snapshotChannels, let fetchedAt = snapshot?.fetchedAt,
           Date.now.timeIntervalSince(fetchedAt) < Double(Self.freshness.components.seconds)
        {
            return
        }
        guard !isRefreshing else {
            queued = subscriptions
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }

        var next: [Subscription]? = subscriptions
        while let current = next {
            queued = nil
            if current.isEmpty {
                show(nil)
                snapshotChannels = []
            } else {
                let (fresh, avatars) = await service.refreshWithAvatars(current.map(\.channel), previous: snapshot)
                if let fresh {
                    show(fresh)
                    snapshotChannels = Set(current.map(\.id))
                    lastError = nil
                    try? cache.save(fresh)
                } else {
                    lastError = String(localized: "Couldn't refresh the feed. Check the connection and try again.")
                }
                onAvatars?(avatars)
            }
            next = queued.flatMap { Set($0.map(\.id)) == snapshotChannels ? nil : $0 }
        }
    }
}
