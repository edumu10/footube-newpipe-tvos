@testable import FooTubeCore
import Foundation
import Testing

@Suite("Channel groups")
struct ChannelGroupsTests {
    private func freshGroups() -> ChannelGroups {
        let suite = "footube-groups-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return ChannelGroups(defaults: defaults)
    }

    @Test func `groups are made, renamed and deleted`() throws {
        let store = freshGroups()
        #expect(store.groups().isEmpty)
        try store.create(" Music ", with: "A")
        try store.create("Lego", with: "A")
        try store.create("music", with: "B")
        try store.create("  ", with: "C")
        #expect(store.groups().map(\.name) == ["Music", "Lego"])
        #expect(store.groups().map(\.channels) == [["A", "B"], ["A"]])

        let music = try #require(store.groups().first)
        try store.rename(music.id, to: "Songs")
        try store.rename(music.id, to: " ")
        #expect(store.groups().first?.name == "Songs")
        #expect(store.groups().first?.id == music.id)

        try store.toggle("A", in: music.id)
        try store.toggle("C", in: music.id)
        #expect(store.groups().first?.channels == ["B", "C"])

        try store.delete(music.id)
        #expect(store.groups().map(\.name) == ["Lego"])
    }

    @Test func `the group filter lists every kept upload of its channels`() {
        func videos(_ prefix: String, channel: String, _ published: String, count: Int) -> [VideoSummary] {
            (0 ..< count).map { index in
                let id = prefix + String(format: "%010d", index)
                return VideoSummary(
                    id: VideoID(id)!, title: id, channel: ChannelRef(id: channel, name: channel), duration: nil, viewCount: nil,
                    published: published, thumbnail: nil,
                )
            }
        }
        let busy = videos("a", channel: "A", "2 hours ago", count: FeedService.limit)
        let quiet = videos("b", channel: "B", "2 months ago", count: 3)
        let snapshot = FeedSnapshot(fetchedAt: .now, items: busy + quiet)
        let group = ChannelGroup(name: "Quiet", channels: ["B", "unsubscribed"])
        #expect(snapshot.videos(for: .group(group.id), favorites: [], groups: [group]) == quiet)
        #expect(snapshot.videos(for: .group("deleted"), favorites: [], groups: [group]).isEmpty)
    }

    @Test func `the group filter is remembered until the group is deleted`() throws {
        let filter = try #require(FeedFilter(rawValue: FeedFilter.group("G").rawValue))
        #expect(filter == .group("G"))
        #expect(FeedFilter(rawValue: "group:") == nil)
        #expect(filter.available(channels: ["A"], favorites: [], groups: ["G"]) == .group("G"))
        #expect(filter.available(channels: ["A"], favorites: ["A"], groups: []) == .all)
        #expect(filter.hidesWatched(general: true, inFavorites: false))
    }
}
