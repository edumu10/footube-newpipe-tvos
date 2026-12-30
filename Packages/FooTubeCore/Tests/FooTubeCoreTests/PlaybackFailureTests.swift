import FooTubeCore
import Foundation
import Testing

/// Answers each attempt with the next result.
private actor ScriptedResolver: StreamResolver {
    private var results: [Result<ResolvedStream, ResolveError>]
    private(set) var attempts = 0

    init(_ results: [Result<ResolvedStream, ResolveError>]) {
        self.results = results
    }

    func resolve(_: VideoID) async throws(ResolveError) -> ResolvedStream {
        attempts += 1
        return try results.removeFirst().get()
    }
}

@Suite("Videos that fail to load")
struct PlaybackFailureTests {
    private let failure = ResolveError.extractionFailed(reason: "regexMatchError")
    private let refusal = ResolveError.unavailable(reason: "private")

    private func id(_ letter: Character) throws -> VideoID {
        try #require(VideoID(String(repeating: letter, count: 11)))
    }

    private func stream(_ id: VideoID) throws -> ResolvedStream {
        try ResolvedStream(videoID: id, url: #require(URL(string: "https://example.com/video")), kind: .muxed(itag: 18, height: 360))
    }

    private func expect(_ skips: inout QueueSkips, fails letter: Character, with error: ResolveError, goesOn: Bool) throws {
        let result = try skips.videoFailed(id(letter), with: error)
        #expect(result == goesOn)
    }

    @Test func `a video that loads is resolved once`() async throws {
        let video = try id("a")
        let resolver = try ScriptedResolver([.success(stream(video))])
        #expect(try await resolver.resolveRetryingOnce(video, delay: .zero).videoID == video)
        #expect(await resolver.attempts == 1)
    }

    @Test func `a failure is tried once more`() async throws {
        let video = try id("a")
        let resolver = try ScriptedResolver([.failure(failure), .success(stream(video))])
        #expect(try await resolver.resolveRetryingOnce(video, delay: .zero).videoID == video)
        #expect(await resolver.attempts == 2)
    }

    @Test func `the second failure is reported`() async throws {
        let video = try id("a")
        let last = ResolveError.noPlayableStream(detail: "HTTP 403")
        let resolver = ScriptedResolver([.failure(failure), .failure(last)])
        await #expect(throws: last) { try await resolver.resolveRetryingOnce(video, delay: .zero) }
        #expect(await resolver.attempts == 2)
    }

    @Test func `a video YouTube refuses to play is not tried again`() async throws {
        let video = try id("a")
        let resolver = ScriptedResolver([.failure(refusal)])
        await #expect(throws: refusal) { try await resolver.resolveRetryingOnce(video, delay: .zero) }
        #expect(await resolver.attempts == 1)
    }

    @Test func `the queue leaves out one failure and stops at the second in a row`() throws {
        var skips = QueueSkips()
        try expect(&skips, fails: "a", with: failure, goesOn: true)
        #expect(try skips.contains(id("a")))
        try expect(&skips, fails: "b", with: failure, goesOn: false)
        // Both may load once the problem is over.
        #expect(try !skips.contains(id("a")))
        #expect(try !skips.contains(id("b")))
    }

    @Test func `a video that loads in between starts the count again`() throws {
        var skips = QueueSkips()
        try expect(&skips, fails: "a", with: failure, goesOn: true)
        skips.videoLoaded()
        try expect(&skips, fails: "b", with: failure, goesOn: true)
        #expect(try skips.contains(id("a")))
    }

    @Test func `videos YouTube refuses to play never stop the queue`() throws {
        var skips = QueueSkips()
        for letter in "abc" {
            try expect(&skips, fails: letter, with: refusal, goesOn: true)
        }
        try expect(&skips, fails: "d", with: failure, goesOn: true)
        try expect(&skips, fails: "e", with: failure, goesOn: false)
        #expect(try skips.contains(id("a")))
        #expect(try !skips.contains(id("d")))
    }

    @Test func `the last failure is kept, with a detail that fits`() throws {
        let suite = "footube-failure-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(LastPlaybackFailure(defaults: defaults).load() == nil)

        let long = ResolveError.extractionFailed(reason: String(repeating: "x", count: 500))
        let saved = try PlaybackFailure(videoID: id("a"), date: Date(timeIntervalSince1970: 1_798_659_000), error: long)
        LastPlaybackFailure(defaults: defaults).save(saved)
        #expect(LastPlaybackFailure(defaults: defaults).load() == saved)
        #expect(saved.detail.count == PlaybackFailure.detailLimit)

        defaults.set(Data("no".utf8), forKey: "lastPlaybackFailure.v1")
        #expect(LastPlaybackFailure(defaults: defaults).load() == nil)
    }
}
