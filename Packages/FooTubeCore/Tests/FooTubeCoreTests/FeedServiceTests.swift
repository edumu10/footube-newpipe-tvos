@testable import FooTubeCore
import Foundation
import Testing

/// Catalog double: per-channel uploads, optional failures and delays; records peak concurrency.
private actor FakeChannels: Catalog {
    let uploads: [String: [VideoSummary]]
    let failing: Set<String>
    let delays: [String: Duration]
    let avatars: [String: URL]
    private(set) var running = 0
    private(set) var peak = 0

    init(uploads: [String: [VideoSummary]], failing: Set<String> = [], delays: [String: Duration] = [:], avatars: [String: URL] = [:]) {
        self.uploads = uploads
        self.failing = failing
        self.delays = delays
        self.avatars = avatars
    }

    func channel(_ id: String) async throws(CatalogError) -> ChannelPage {
        running += 1
        peak = max(peak, running)
        try? await Task.sleep(for: delays[id] ?? .milliseconds(20))
        running -= 1
        if failing.contains(id) {
            throw .requestFailed("offline")
        }
        return ChannelPage(
            channel: ChannelRef(id: id, name: id), avatar: avatars[id], handle: nil, subscriberCount: nil, videoCount: nil, description: nil,
            videos: ResultsPage(items: uploads[id] ?? [], next: nil),
            playlists: nil,
        )
    }

    func search(_: String) async throws(CatalogError) -> ResultsPage {
        throw .requestFailed("unused")
    }

    func moreSearchResults(_: PageCursor) async throws(CatalogError) -> ResultsPage {
        throw .requestFailed("unused")
    }

    func moreChannelVideos(_: PageCursor) async throws(CatalogError) -> ResultsPage {
        throw .requestFailed("unused")
    }

    func details(_: VideoID) async throws(CatalogError) -> VideoDetails {
        throw .requestFailed("unused")
    }

    func playlists(_: PlaylistsCursor) async throws(CatalogError) -> PlaylistsPage {
        throw .requestFailed("unused")
    }

    func playlistVideos(_: String) async throws(CatalogError) -> ResultsPage {
        throw .requestFailed("unused")
    }

    func morePlaylistVideos(_: PageCursor) async throws(CatalogError) -> ResultsPage {
        throw .requestFailed("unused")
    }

    func suggestions(_: String) async throws(CatalogError) -> [String] {
        throw .requestFailed("unused")
    }
}

@Suite("Feed refresh")
struct FeedServiceTests {
    private func video(_ id: String, channel: String, _ published: String) -> VideoSummary {
        VideoSummary(id: VideoID(id)!, title: id, channel: ChannelRef(id: channel, name: channel), duration: nil, viewCount: nil, published: published, thumbnail: nil)
    }

    private func refs(_ ids: String...) -> [ChannelRef] {
        ids.map { ChannelRef(id: $0, name: $0) }
    }

    @Test func `a failing channel keeps its videos from the previous feed`() async throws {
        let previous = FeedSnapshot(fetchedAt: .distantPast, items: [video("bbbbbbbbbbb", channel: "B", "1 day ago")])
        let catalog = FakeChannels(uploads: ["A": [video("aaaaaaaaaaa", channel: "A", "2 hours ago")]], failing: ["B"])
        let snapshot = try #require(await FeedService(catalog: catalog).refresh(refs("A", "B"), previous: previous))
        #expect(snapshot.items.map(\.id.rawValue) == ["aaaaaaaaaaa", "bbbbbbbbbbb"])
    }

    @Test func `all channels failing yields no snapshot`() async {
        let catalog = FakeChannels(uploads: [:], failing: ["A", "B"])
        #expect(await FeedService(catalog: catalog).refresh(refs("A", "B")) == nil)
    }

    @Test func `avatars of loaded channels come with the feed`() async throws {
        let avatar = try #require(URL(string: "https://yt3.ggpht.com/a.jpg"))
        let catalog = FakeChannels(uploads: [:], failing: ["B"], avatars: ["A": avatar, "B": avatar])
        let result = await FeedService(catalog: catalog).refreshWithAvatars(refs("A", "B", "C"))
        #expect(result.avatars == ["A": avatar])
        #expect(result.snapshot != nil)
    }

    @Test func `no subscriptions yields an empty snapshot`() async throws {
        let snapshot = try #require(await FeedService(catalog: FakeChannels(uploads: [:])).refresh([]))
        #expect(snapshot.items.isEmpty)
    }

    @Test func `at most four channels are fetched at once`() async {
        let ids = (0 ..< 10).map { "C\($0)" }
        let catalog = FakeChannels(uploads: [:])
        _ = await FeedService(catalog: catalog).refresh(ids.map { ChannelRef(id: $0, name: $0) })
        #expect(await catalog.peak == FeedService.maxConcurrentChannels)
    }

    @Test func `a channel that posts rarely keeps its videos when busy channels fill the feed`() async throws {
        func id(_ prefix: String, _ index: Int) -> String {
            prefix + String(format: "%010d", index)
        }
        let busy = (0 ..< FeedService.limit).map { video(id("a", $0), channel: "A", "2 hours ago") }
        let quiet = (0 ..< 30).map { video(id("b", $0), channel: "B", "hace 7 días") }
        let service = FeedService(catalog: FakeChannels(uploads: ["A": busy, "B": quiet]))
        let snapshot = try #require(await service.refresh(refs("A", "B")))
        #expect(snapshot.videos(from: "B") == Array(quiet.prefix(FeedService.perChannel)))
        #expect(snapshot.videos(from: nil) == busy)

        // Offline for B: the next refresh takes its videos over from this snapshot.
        let offline = FeedService(catalog: FakeChannels(uploads: ["A": busy], failing: ["B"]))
        let next = try #require(await offline.refresh(refs("A", "B"), previous: snapshot))
        #expect(next.videos(from: "B") == snapshot.videos(from: "B"))
    }

    /// Collects partial results.
    private actor Partials {
        private(set) var snapshots: [FeedSnapshot] = []

        func add(_ snapshot: FeedSnapshot) {
            snapshots.append(snapshot)
        }
    }

    @Test func `partial results keep the videos of pending channels and drop removed ones`() async throws {
        let ids = (0 ..< FeedService.partialBatch + 2).map { "C\($0)" }
        func videoID(_ prefix: String, _ index: Int) -> String {
            prefix + String(format: "%010d", index)
        }
        let old = ids.indices.map { video(videoID("a", $0), channel: ids[$0], "2 days ago") }
        let previous = FeedSnapshot(
            fetchedAt: .distantPast,
            items: old + [video("zzzzzzzzzzz", channel: "removed", "3 days ago")],
            channels: Set(ids + ["removed"]),
        )
        let uploads = Dictionary(uniqueKeysWithValues: ids.indices.map { (ids[$0], [video(videoID("b", $0), channel: ids[$0], "1 hour ago")]) })
        // The last channel answers long after the others.
        let last = try #require(ids.last)
        let service = FeedService(catalog: FakeChannels(uploads: uploads, delays: [last: .seconds(1)]))
        let partials = Partials()
        let result = await service.refreshWithAvatars(
            ids.map { ChannelRef(id: $0, name: $0) },
            previous: previous,
            onPartial: { await partials.add($0) },
        )

        let partial = try #require(await partials.snapshots.first)
        #expect(await partials.snapshots.count == 1)
        #expect(partial.channels == nil)
        #expect(!partial.isFresh(for: Set(ids)))
        #expect(partial.fetchedAt == previous.fetchedAt)
        #expect(partial.videos(from: last).map(\.id.rawValue) == [videoID("a", ids.count - 1)])
        #expect(partial.items.count == ids.count)
        #expect(partial.items.filter { $0.published == "1 hour ago" }.count == FeedService.partialBatch)
        #expect(partial.videos(from: "removed").isEmpty)

        let complete = try #require(result.snapshot)
        #expect(complete.channels == Set(ids))
        #expect(complete.items.map(\.id.rawValue) == ids.indices.map { videoID("b", $0) })
    }

    @Test func `no partial results when every channel fails`() async {
        let ids = (0 ..< FeedService.partialBatch * 2).map { "C\($0)" }
        let partials = Partials()
        let result = await FeedService(catalog: FakeChannels(uploads: [:], failing: Set(ids))).refreshWithAvatars(
            ids.map { ChannelRef(id: $0, name: $0) },
            onPartial: { await partials.add($0) },
        )
        #expect(result.snapshot == nil)
        #expect(await partials.snapshots.isEmpty)
    }

    @Test func `a recent complete feed of the same channels is fresh`() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func snapshot(age: Double, channels: Set<String>?) -> FeedSnapshot {
            FeedSnapshot(fetchedAt: now.addingTimeInterval(-age), items: [], channels: channels)
        }
        #expect(snapshot(age: 599, channels: ["A", "B"]).isFresh(for: ["B", "A"], now: now))
        #expect(!snapshot(age: 600, channels: ["A", "B"]).isFresh(for: ["A", "B"], now: now))
        #expect(!snapshot(age: 5, channels: ["A", "B"]).isFresh(for: ["A"], now: now))
        #expect(!snapshot(age: 5, channels: ["A"]).isFresh(for: ["A", "B"], now: now))
        #expect(!snapshot(age: 5, channels: nil).isFresh(for: ["A"], now: now))
        #expect(!snapshot(age: -3600, channels: ["A"]).isFresh(for: ["A"], now: now))
    }

    @Test func `equal ages follow channel order, not completion order`() async throws {
        // A finishes last, but is listed first.
        let catalog = FakeChannels(
            uploads: ["A": [video("aaaaaaaaaaa", channel: "A", "1 day ago")], "B": [video("bbbbbbbbbbb", channel: "B", "1 day ago")]],
            delays: ["A": .milliseconds(200), "B": .milliseconds(1)],
        )
        let snapshot = try #require(await FeedService(catalog: catalog).refresh(refs("A", "B")))
        #expect(snapshot.items.map(\.id.rawValue) == ["aaaaaaaaaaa", "bbbbbbbbbbb"])
    }
}
