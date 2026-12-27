import FooTubeCore
import Foundation
import Testing

@Suite("Channels with new videos")
struct NewVideosTests {
    private func video(_ id: String, channel: String, _ published: String?) -> VideoSummary {
        VideoSummary(id: VideoID(id)!, title: id, channel: ChannelRef(id: channel, name: channel), duration: nil, viewCount: nil, published: published, thumbnail: nil)
    }

    @Test func `only recent unwatched videos mark their channel`() {
        let snapshot = FeedSnapshot(fetchedAt: .now, items: [
            video("aaaaaaaaaaa", channel: "seen", "2 hours ago"),
            video("bbbbbbbbbbb", channel: "partly seen", "hace 1 día"),
            video("ccccccccccc", channel: "partly seen", "hace 7 días"),
            video("ddddddddddd", channel: "old", "2 weeks ago"),
            video("eeeeeeeeeee", channel: "scheduled", nil),
            video("fffffffffff", channel: "partly seen", "1 year ago"),
        ])
        let watched: Set = ["aaaaaaaaaaa", "bbbbbbbbbbb"]
        #expect(NewVideos(snapshot).channelIDs { watched.contains($0.rawValue) } == ["partly seen"])
        #expect(NewVideos(snapshot).channelIDs { _ in false } == ["seen", "partly seen"])
        #expect(NewVideos(snapshot).channelIDs { _ in true }.isEmpty)
    }

    @Test func `no feed marks nothing`() {
        #expect(NewVideos(nil).channelIDs { _ in false }.isEmpty)
    }
}
