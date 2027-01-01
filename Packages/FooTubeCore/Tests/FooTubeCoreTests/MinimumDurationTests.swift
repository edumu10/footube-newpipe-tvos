import FooTubeCore
import Testing

struct MinimumDurationTests {
    @Test func `durations as YouTube shows them`() {
        #expect(video("0:59").seconds == 59)
        #expect(video("4:05").seconds == 245)
        #expect(video("1:02:03").seconds == 3723)
        for unknown in [nil, "", "LIVE", "Shorts", "12", "1:xx", "1:"] {
            #expect(video(unknown).seconds == nil)
        }
    }

    @Test func `shorter videos are left out, unknown durations stay`() {
        let videos = [video("0:59"), video("1:00"), video("4:59"), video("5:00"), video("1:00:00"), video("LIVE"), video(nil)]
        func kept(_ minimum: MinimumDuration, _ filter: FeedFilter = .all) -> [String?] {
            minimum.videos(videos, for: filter).map(\.duration)
        }
        #expect(kept(.off).count == videos.count)
        #expect(kept(.oneMinute) == ["1:00", "4:59", "5:00", "1:00:00", "LIVE", nil])
        #expect(kept(.fiveMinutes) == ["5:00", "1:00:00", "LIVE", nil])
        #expect(kept(.fiveMinutes, .favorites) == kept(.fiveMinutes))
        #expect(kept(.fiveMinutes, .group("g")) == kept(.fiveMinutes))
        #expect(kept(.fiveMinutes, .channel("UC")).count == videos.count)
    }

    @Test func `the setting goes round its choices`() {
        #expect(MinimumDuration.off.next == .oneMinute)
        #expect(MinimumDuration.oneMinute.next == .twoMinutes)
        #expect(MinimumDuration.twoMinutes.next == .fiveMinutes)
        #expect(MinimumDuration.fiveMinutes.next == .off)
    }

    private func video(_ duration: String?) -> VideoSummary {
        VideoSummary(id: VideoID("aaaaaaaaaaa")!, title: "", channel: nil, duration: duration, viewCount: nil, published: nil, thumbnail: nil)
    }
}
