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
