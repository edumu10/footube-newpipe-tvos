@testable import FooTubeCore
import Foundation
import Testing

@Suite("Favorite videos")
struct FavoriteVideosTests {
    let first = VideoID("r1jOsar2zV4")!
    let second = VideoID("aiDHXKRxLeQ")!

    private func freshDefaults() -> UserDefaults {
        let suite = "footube-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func summary(_ id: VideoID, title: String? = nil) -> VideoSummary {
        VideoSummary(id: id, title: title ?? id.rawValue, channel: nil, duration: nil, viewCount: nil, published: nil, thumbnail: nil)
    }

    @Test func `adds and removes videos, newest first`() throws {
        let store = FavoriteVideos(defaults: freshDefaults())
        #expect(store.videos().isEmpty)

        try store.add(summary(first))
        try store.add(summary(second))
        #expect(store.videos().map(\.id) == [second, first])

        try store.remove(second)
        #expect(store.videos().map(\.id) == [first])
        try store.remove(second)
        #expect(store.videos().map(\.id) == [first])
    }

    @Test func `adding a favorite again keeps its place and doesn't duplicate it`() throws {
        let store = FavoriteVideos(defaults: freshDefaults())
        try store.add(summary(first))
        try store.add(summary(second))
        try store.add(summary(first))
        #expect(store.videos().map(\.id) == [second, first])
    }

    @Test func `persists across instances, without view count and age`() throws {
        let defaults = freshDefaults()
        let thumbnail = URL(string: "https://i.ytimg.com/vi/\(first.rawValue)/hqdefault.jpg")
        let channel = ChannelRef(id: "UC1", name: "Channel")
        let video = VideoSummary(id: first, title: "Title", channel: channel, duration: "1:00", viewCount: "1 view", published: "3 days ago", thumbnail: thumbnail)
        try FavoriteVideos(defaults: defaults).add(video)
        #expect(FavoriteVideos(defaults: defaults).videos() == [
            VideoSummary(id: first, title: "Title", channel: channel, duration: "1:00", viewCount: nil, published: nil, thumbnail: thumbnail),
        ])
    }

    @Test func `a full list refuses another video and keeps every favorite`() throws {
        let store = FavoriteVideos(defaults: freshDefaults())
        for index in 0 ..< FavoriteVideos.capacity {
            try store.add(summary(#require(VideoID(String(format: "v%010d", index)))))
        }
        let full = store.videos()
        #expect(full.count == FavoriteVideos.capacity)
        #expect(throws: FavoriteVideos.Failure.full) { try store.add(summary(first)) }
        #expect(store.videos() == full)

        try store.add(full[5]) // already a favorite: not an error
        try store.remove(full[5].id)
        try store.add(summary(first))
        #expect(store.videos().first?.id == first)
    }

    @Test func `corrupt data reads as empty`() throws {
        let defaults = freshDefaults()
        defaults.set(Data("not json".utf8), forKey: "favoriteVideos.v1")
        let store = FavoriteVideos(defaults: defaults)
        #expect(store.videos().isEmpty)
        try store.add(summary(first))
        #expect(store.videos().map(\.id) == [first])
    }

    @Test func `favorite videos and Watch Later are separate lists`() throws {
        let defaults = freshDefaults()
        try FavoriteVideos(defaults: defaults).add(summary(first))
        try WatchLaterStore(defaults: defaults).add(summary(second))
        #expect(FavoriteVideos(defaults: defaults).videos().map(\.id) == [first])
        #expect(WatchLaterStore(defaults: defaults).items().map(\.id) == [second])
    }
}
