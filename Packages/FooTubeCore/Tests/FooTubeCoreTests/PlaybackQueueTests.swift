import FooTubeCore
import Foundation
import Testing

@Suite("Playback queue")
struct PlaybackQueueTests {
    private func freshDefaults() -> UserDefaults {
        let suite = "footube-queue-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func video(_ id: String, title: String = "") throws -> VideoSummary {
        try VideoSummary(id: #require(VideoID(id)), title: title, channel: nil, duration: "10:00", viewCount: nil, published: nil, thumbnail: nil)
    }

    private func ids(_ queue: PlaybackQueue) -> [String] {
        queue.videos().map { String($0.id.rawValue.prefix(1)) }
    }

    @Test func `added videos play in order and are kept`() throws {
        let defaults = freshDefaults()
        for id in ["aaaaaaaaaaa", "bbbbbbbbbbb", "aaaaaaaaaaa"] {
            try PlaybackQueue(defaults: defaults).append(video(id))
        }
        #expect(ids(PlaybackQueue(defaults: defaults)) == ["a", "b"])
    }

    @Test func `play next puts a new or queued video first`() throws {
        let queue = PlaybackQueue(defaults: freshDefaults())
        try queue.append(video("aaaaaaaaaaa"))
        try queue.append(video("bbbbbbbbbbb"))
        try queue.playNext(video("ccccccccccc"))
        #expect(ids(queue) == ["c", "a", "b"])
        try queue.playNext(video("bbbbbbbbbbb"))
        #expect(ids(queue) == ["b", "c", "a"])
    }

    @Test func `a playlist goes first in its order, before the queued videos`() throws {
        let queue = PlaybackQueue(defaults: freshDefaults())
        try queue.append(video("aaaaaaaaaaa"))
        try queue.append(video("bbbbbbbbbbb"))
        try queue.playNext([video("ccccccccccc"), video("bbbbbbbbbbb"), video("ddddddddddd"), video("ccccccccccc")])
        #expect(ids(queue) == ["c", "b", "d", "a"])
    }

    @Test func `removing one and clearing`() throws {
        let queue = PlaybackQueue(defaults: freshDefaults())
        try queue.append(video("aaaaaaaaaaa"))
        try queue.append(video("bbbbbbbbbbb"))
        try queue.remove(#require(VideoID("aaaaaaaaaaa")))
        #expect(ids(queue) == ["b"])
        queue.clear()
        #expect(queue.videos().isEmpty)
    }

    @Test func `a full queue takes no more at the end, but still a next video`() throws {
        let queue = PlaybackQueue(defaults: freshDefaults())
        for index in 0 ..< PlaybackQueue.limit {
            try queue.append(video(String(format: "a%010d", index)))
        }
        try queue.append(video("bbbbbbbbbbb"))
        #expect(queue.videos().count == PlaybackQueue.limit)
        #expect(queue.videos().last?.id.rawValue == String(format: "a%010d", PlaybackQueue.limit - 1))
        try queue.playNext(video("bbbbbbbbbbb"))
        #expect(queue.videos().count == PlaybackQueue.limit)
        #expect(queue.videos().first?.id.rawValue == "bbbbbbbbbbb")
    }

    @Test func `unreadable data counts as empty`() {
        let defaults = freshDefaults()
        defaults.set(Data("no".utf8), forKey: "playbackQueue.v1")
        #expect(PlaybackQueue(defaults: defaults).videos().isEmpty)
    }
}
