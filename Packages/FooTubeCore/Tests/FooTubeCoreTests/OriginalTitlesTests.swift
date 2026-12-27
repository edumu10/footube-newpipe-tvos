@testable import FooTubeCore
import Foundation
import Testing

@Suite("Original titles")
struct OriginalTitlesTests {
    private let blender = VideoID("sO_lhW8av3U")!

    private func video(_ id: VideoID, title: String) -> VideoSummary {
        VideoSummary(id: id, title: title, channel: ChannelRef(id: "UCSMOQeBJ2RAnuFungnQOxLg", name: "Blender"), duration: "2:29", viewCount: nil, published: "vor 2 Wochen", thumbnail: nil)
    }

    private func json(_ object: [String: Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: object)
    }

    /// Lists in Spanish; no title is foreign unless told otherwise, so that tests don't depend on guesses.
    private func titles(_ server: StubURLProtocol.Server, file: URL? = nil, isForeign: @escaping @Sendable (String) -> Bool = { _ in false }) -> OriginalTitles {
        OriginalTitles(session: server.session, baseURL: server.baseURL, file: file, timeout: .seconds(2), listLanguage: "es", isForeign: isForeign)
    }

    @Test func `the oEmbed title replaces the translated one and keeps the other fields`() async throws {
        let server = StubURLProtocol.Server([.response(status: 200, body: json(["title": "Blender Conference 2026 Recap", "author_name": "Blender"]))])
        let result = await titles(server).preferred(for: [video(blender, title: "Blender Conference 2026 Rückblick")])
        #expect(result.map(\.title) == ["Blender Conference 2026 Recap"])
        #expect(result.first?.published == "vor 2 Wochen")
        #expect(result.first?.duration == "2:29")
        let request = try #require(server.requests.first)
        #expect(request.path == "/oembed")
        let query = URLComponents(string: "https://x/?" + (request.query ?? ""))?.queryItems ?? []
        #expect(query.first { $0.name == "url" }?.value == "https://www.youtube.com/watch?v=sO_lhW8av3U")
    }

    @Test func `a known title needs no request, also after a restart`() async {
        let file = FileManager.default.temporaryDirectory.appending(path: "original-titles-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let server = StubURLProtocol.Server([.response(status: 200, body: json(["title": "Recap"]))])
        _ = await titles(server, file: file).preferred(for: [video(blender, title: "Rückblick")])
        let again = await titles(server, file: file).preferred(for: [video(blender, title: "Rückblick"), video(blender, title: "Rückblick")])
        #expect(again.map(\.title) == ["Recap", "Recap"])
        #expect(server.requests.count == 1)
    }

    @Test func `embedding disabled falls back to the player's title`() async throws {
        let server = StubURLProtocol.Server([
            .response(status: 401),
            .response(status: 200, body: json(["playabilityStatus": ["status": "UNPLAYABLE"], "videoDetails": ["videoId": "sO_lhW8av3U", "title": "Recap"]])),
        ])
        let result = await titles(server).preferred(for: [video(blender, title: "Rückblick")])
        #expect(result.map(\.title) == ["Recap"])
        let player = try #require(server.requests.last)
        #expect(player.method == "POST")
        #expect(player.path == "/youtubei/v1/player")
        let body = try #require(JSONSerialization.jsonObject(with: player.body) as? [String: Any])
        #expect(body["videoId"] as? String == "sO_lhW8av3U")
    }

    @Test func `a live video without an oEmbed title falls back to the player`() async {
        let server = StubURLProtocol.Server([
            .response(status: 200, body: json(["type": "video", "html": "<iframe title=\"Live\"></iframe>"])),
            .response(status: 200, body: json(["videoDetails": ["videoId": "sO_lhW8av3U", "title": "Live now"]])),
        ])
        let result = await titles(server).preferred(for: [video(blender, title: "Jetzt live")])
        #expect(result.map(\.title) == ["Live now"])
    }

    @Test func `a player answer about another video is not taken`() async {
        let server = StubURLProtocol.Server([
            .response(status: 401),
            .response(status: 200, body: json(["videoDetails": ["videoId": "dQw4w9WgXcQ", "title": "Other"]])),
        ])
        let result = await titles(server).preferred(for: [video(blender, title: "Rückblick")])
        #expect(result.map(\.title) == ["Rückblick"])
    }

    @Test func `a failed lookup keeps the list's title and is tried again`() async {
        let server = StubURLProtocol.Server([
            .failure(.timedOut),
            .response(status: 500),
            .response(status: 200, body: json(["title": "Recap"])),
        ])
        let lookup = titles(server)
        let first = await lookup.preferred(for: [video(blender, title: "Rückblick")])
        #expect(first.map(\.title) == ["Rückblick"])
        let second = await lookup.preferred(for: [video(blender, title: "Rückblick")])
        #expect(second.map(\.title) == ["Recap"])
        #expect(server.requests.count == 3)
    }

    @Test func `the order of the list is kept`() async {
        let ids = ["aaaaaaaaaaa", "bbbbbbbbbbb", "ccccccccccc"].map { VideoID($0)! }
        // Every lookup gets the same answer, whichever finishes first.
        let server = StubURLProtocol.Server(Array(repeating: .response(status: 200, body: json(["title": "Original"])), count: 3))
        let result = await titles(server).preferred(for: ids.map { video($0, title: "Übersetzt") })
        #expect(result.map(\.id) == ids)
        #expect(result.allSatisfy { $0.title == "Original" })
    }

    @Test func `an original in another language keeps the list's translation`() async {
        let server = StubURLProtocol.Server([.response(status: 200, body: json(["title": "長崎旅行｜列車でたどる日本の原風景"]))])
        let translated = "Por la tranquila campiña japonesa en tren | 3 días en Nagasaki"
        let result = await titles(server, isForeign: { _ in true }).preferred(for: [video(blender, title: translated)])
        #expect(result.map(\.title) == [translated])
        #expect(server.requests.count == 1)
    }

    private func watchPage(title: String) -> Data {
        let info: [String: Any] = ["videoPrimaryInfoRenderer": ["title": ["runs": [["text": title]]]]]
        let empty: [String: Any] = [:]
        return json(["contents": ["twoColumnWatchNextResults": ["results": ["results": ["contents": [info, empty]]]]]])
    }

    @Test func `a foreign title without a translation is shown in English, also after a restart`() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "original-titles-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let original = "ポルトガル旅の未公開シーン集"
        let server = StubURLProtocol.Server([
            .response(status: 200, body: json(["title": original])),
            .response(status: 200, body: watchPage(title: "Unseen Moments from Our Portugal Trip")),
        ])
        let first = await titles(server, file: file, isForeign: { _ in true }).preferred(for: [video(blender, title: original)])
        #expect(first.map(\.title) == ["Unseen Moments from Our Portugal Trip"])
        let again = await titles(server, file: file, isForeign: { _ in true }).preferred(for: [video(blender, title: original)])
        #expect(again.map(\.title) == ["Unseen Moments from Our Portugal Trip"])
        #expect(server.requests.count == 2)
        let request = try #require(server.requests.last)
        #expect(request.path == "/youtubei/v1/next")
        let body = try #require(JSONSerialization.jsonObject(with: request.body) as? [String: Any])
        #expect(body["videoId"] as? String == "sO_lhW8av3U")
    }

    @Test func `a foreign title stays as uploaded when the English lookup fails`() async {
        let original = "ポルトガル旅の未公開シーン集"
        let server = StubURLProtocol.Server([.response(status: 200, body: json(["title": original])), .response(status: 403)])
        let result = await titles(server, isForeign: { _ in true }).preferred(for: [video(blender, title: original)])
        #expect(result.map(\.title) == [original])
    }

    @Test func `titles cached before English ones existed still load`() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "original-titles-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(#"[{"id":"sO_lhW8av3U","title":"Recap"}]"#.utf8).write(to: file)
        let server = StubURLProtocol.Server([])
        let result = await titles(server, file: file).preferred(for: [video(blender, title: "Resumen")])
        #expect(result.map(\.title) == ["Recap"])
        #expect(server.requests.isEmpty)
    }

    @Test func `a Short stays a Short with its original title`() async {
        let server = StubURLProtocol.Server([.response(status: 200, body: json(["title": "Recap"]))])
        let short = VideoSummary(id: blender, title: "Resumen", channel: nil, duration: "0:45", viewCount: nil, published: nil, thumbnail: nil, isShort: true)
        let result = await titles(server).preferred(for: [short])
        #expect(result.map(\.title) == ["Recap"])
        #expect(result.first?.isShort == true)
    }

    @Test(arguments: [
        "The Ultimate Scandinavia Trip | 7 Days Across Denmark, Norway and Sweden",
        "How I built a wooden table for my living room",
        "Cómo construí una mesa de madera para el salón de mi casa",
        "",
    ])
    func `English, Spanish and empty titles are not foreign to a Spanish device`(title: String) {
        #expect(!OriginalTitles.isForeign(title, listLanguage: "es"))
    }

    @Test(arguments: [
        "長崎旅行｜列車でたどる日本の原風景、海辺の駅から棚田と温泉の町をめぐる2泊3日",
        "韓国の古都と伝統の村を旅する｜慶州・安東、幻想的な火祭りの夜",
        "Wie ich einen Holztisch für mein Wohnzimmer gebaut habe",
    ])
    func `titles in other languages are foreign`(title: String) {
        #expect(OriginalTitles.isForeign(title, listLanguage: "es"))
    }
}
