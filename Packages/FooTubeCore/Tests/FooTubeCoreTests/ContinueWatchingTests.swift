import FooTubeCore
import Foundation
import Testing

@Suite("Continue watching")
struct ContinueWatchingTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func freshDefaults() -> UserDefaults {
        let suite = "footube-continue-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func video(_ index: Int) -> VideoSummary {
        let id = String(format: "v%010d", index)
        return VideoSummary(id: VideoID(id)!, title: id, channel: nil, duration: nil, viewCount: nil, published: nil, thumbnail: nil)
    }

    private func entry(_ index: Int, position: Double = 300, watched: Bool = false, playedAfter seconds: Double = 0) -> WatchEntry {
        WatchEntry(videoID: video(index).id, position: position, duration: 600, updatedAt: start + seconds, watched: watched)
    }

    private func row(_ entries: [WatchEntry], count: Int, removed: [VideoID: Date] = [:]) -> [VideoSummary] {
        ContinueWatching.videos((0 ..< count).map(video), removed: removed) { id in entries.first { $0.videoID == id } }
    }

    @Test func `only started and unfinished videos are listed, in history order`() {
        let entries = [entry(0), entry(1, watched: true), entry(2, position: 5), entry(3, position: 590), entry(4)]
        #expect(row(entries, count: 6) == [video(0), video(4)])
        #expect(row([], count: 6).isEmpty)
    }

    @Test func `at most ten videos are listed`() {
        #expect(row((0 ..< 15).map { entry($0) }, count: 15) == (0 ..< 10).map(video))
    }

    @Test func `a removed video comes back once it is played again`() {
        let defaults = freshDefaults()
        ContinueWatching(defaults: defaults).remove(entry(0))
        let removed = ContinueWatching(defaults: defaults).removed()
        #expect(row([entry(0), entry(1)], count: 2, removed: removed) == [video(1)])
        #expect(row([entry(0, playedAfter: 60), entry(1)], count: 2, removed: removed) == [video(0), video(1)])

        ContinueWatching(defaults: defaults).clear()
        #expect(ContinueWatching(defaults: defaults).removed().isEmpty)
    }
}
