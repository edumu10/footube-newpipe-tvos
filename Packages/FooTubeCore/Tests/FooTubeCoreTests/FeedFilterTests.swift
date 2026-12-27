@testable import FooTubeCore
import Foundation
import Testing

@Suite("Feed filter")
struct FeedFilterTests {
    private func videos(_ prefix: String, channel: String, _ published: String, count: Int) -> [VideoSummary] {
        (0 ..< count).map { index in
            let id = prefix + String(format: "%010d", index)
            return VideoSummary(
                id: VideoID(id)!, title: id, channel: ChannelRef(id: channel, name: channel), duration: nil, viewCount: nil,
                published: published, thumbnail: nil,
            )
        }
    }

    @Test func `favorites include channels that post rarely, newest first`() {
        let busy = videos("a", channel: "A", "2 hours ago", count: FeedService.limit)
        let quiet = videos("b", channel: "B", "hace 2 meses", count: 3)
        let weekly = videos("c", channel: "C", "5 days ago", count: 2)
        let items = FeedMerger.merge([busy, quiet, weekly], limit: FeedService.limit, perChannel: FeedService.perChannel)
        let snapshot = FeedSnapshot(fetchedAt: .now, items: items)

        #expect(snapshot.videos(for: .favorites, favorites: ["B", "C"]) == weekly + quiet)
        #expect(snapshot.videos(for: .favorites, favorites: ["A", "B"]) == busy + quiet)
        #expect(snapshot.videos(for: .favorites, favorites: []).isEmpty)
        #expect(snapshot.videos(for: .all, favorites: ["B"]) == busy)
        #expect(snapshot.videos(for: .channel("B"), favorites: []) == quiet)
    }

    @Test func `a filter with nothing left falls back to all`() {
        let channels: Set = ["A", "B"]
        #expect(FeedFilter.favorites.available(channels: channels, favorites: ["A"]) == .favorites)
        #expect(FeedFilter.favorites.available(channels: channels, favorites: []) == .all)
        #expect(FeedFilter.channel("B").available(channels: channels, favorites: []) == .channel("B"))
        #expect(FeedFilter.channel("C").available(channels: channels, favorites: ["A"]) == .all)
        #expect(FeedFilter.all.available(channels: channels, favorites: ["A"]) == .all)
    }
}
