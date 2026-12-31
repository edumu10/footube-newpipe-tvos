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

    @Test(arguments: [FeedFilter.all, .favorites, .channel("UCabc:1")])
    func `a filter survives being saved`(filter: FeedFilter) {
        #expect(FeedFilter(rawValue: filter.rawValue) == filter)
    }

    @Test(arguments: ["", "channel:", "channels:UCabc", "Favorites"])
    func `an unknown saved filter is rejected`(text: String) {
        #expect(FeedFilter(rawValue: text) == nil)
    }

    @Test func `a saved filter that is not valid now shows all and comes back with its channel`() throws {
        let saved = try #require(FeedFilter(rawValue: "channel:B"))
        #expect(saved.available(channels: [], favorites: []) == .all)
        #expect(saved.available(channels: ["A"], favorites: ["A"]) == .all)
        #expect(saved.available(channels: ["A", "B"], favorites: []) == .channel("B"))
    }

    @Test func `favorites follow the general setting until their button is used`() {
        #expect(FeedFilter.favorites.hidesWatched(general: true, inFavorites: nil))
        #expect(!FeedFilter.favorites.hidesWatched(general: false, inFavorites: nil))
        #expect(FeedFilter.favorites.hidesWatched(general: false, inFavorites: true))
        #expect(!FeedFilter.favorites.hidesWatched(general: true, inFavorites: false))
        for filter in [FeedFilter.all, .channel("A")] {
            #expect(filter.hidesWatched(general: true, inFavorites: false))
            #expect(!filter.hidesWatched(general: false, inFavorites: true))
        }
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
