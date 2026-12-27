import FooTubeCore
import Foundation
import Observation

/// Subscriptions feed: shows the cached snapshot instantly, then refreshes from YouTube if it isn't
/// recent, showing channels as they arrive. Only complete refreshes are saved.
@MainActor
@Observable
final class FeedModel {
    private(set) var snapshot: FeedSnapshot?
    /// Recent uploads in `snapshot`, for the mark of channels with something new.
    private(set) var newVideos: NewVideos
    private(set) var isRefreshing = false
    private(set) var lastError: String?

    /// Avatars seen during a refresh, by channel ID (`SubscriptionsModel` keeps the missing ones).
    @ObservationIgnored var onAvatars: (@MainActor ([String: URL]) -> Void)?

    private let service: FeedService
    private let cache: FeedCache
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

    /// Refreshes unless the snapshot already covers these channels and is fresh, also right after launch.
    /// `force` ignores freshness (Refresh button). A request arriving mid-refresh runs once the current
    /// one ends.
    func refresh(_ subscriptions: [Subscription], force: Bool = false) async {
        guard !isRefreshing else {
            queued = subscriptions
            return
        }
        if !force, snapshot?.isFresh(for: Set(subscriptions.map(\.id))) ?? false {
            return
        }
        isRefreshing = true
        // A task of its own: views cancel theirs when they redraw or disappear, and channels that fail
        // for that reason must not end up in a feed saved as complete.
        await Task { await run(subscriptions) }.value
    }

    private func run(_ subscriptions: [Subscription]) async {
        defer { isRefreshing = false }
        var next: [Subscription]? = subscriptions
        while let current = next {
            queued = nil
            if current.isEmpty {
                show(nil)
            } else {
                let (fresh, avatars) = await service.refreshWithAvatars(
                    current.map(\.channel),
                    previous: snapshot,
                    onPartial: { partial in await self.show(partial) },
                )
                if let fresh {
                    show(fresh)
                    lastError = nil
                    try? cache.save(fresh)
                } else {
                    lastError = String(localized: "Couldn't refresh the feed. Check the connection and try again.")
                }
                onAvatars?(avatars)
            }
            next = queued.flatMap { Set($0.map(\.id)) == snapshot?.channels ?? [] ? nil : $0 }
        }
    }
}
