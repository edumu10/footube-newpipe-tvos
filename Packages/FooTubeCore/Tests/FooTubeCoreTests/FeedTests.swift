@testable import FooTubeCore
import Foundation
import Testing

@Suite("Subscriptions feed")
struct FeedTests {
    @Test(arguments: [
        ("12 seconds ago", 12),
        ("1 minute ago", 60),
        ("5 hours ago", 18000),
        ("1 day ago", 86400),
        ("3 days ago", 259_200),
        ("2 weeks ago", 1_209_600),
        ("1 month ago", 2_592_000),
        ("4 years ago", 126_144_000),
        ("Streamed 2 hours ago", 7200),
        ("Premiered 6 days ago", 518_400),
    ] as [(String, Double)])
    func `parses YouTube relative ages`(text: String, seconds: Double) {
        #expect(FeedMerger.age(of: text) == seconds)
    }

    @Test(arguments: [
        ("vor 30 Sekunden", 30),
        ("vor 1 Sekunde", 1),
        ("vor 5 Minuten", 300),
        ("vor 1 Stunde", 3600),
        ("vor 16 Stunden", 57600),
        ("vor 1 Tag", 86400),
        ("vor 7 Tagen", 604_800),
        ("vor 2 Wochen", 1_209_600),
        ("vor 1 Monat", 2_592_000),
        ("vor 3 Monaten", 7_776_000),
        ("vor 1 Jahr", 31_536_000),
        ("vor 2 Jahren", 63_072_000),
        ("vor 2 Tagen gestreamt", 172_800),
        ("Gestreamt vor 2 Stunden", 7200),
        ("Premiere vor 6 Tagen", 518_400),
    ] as [(String, Double)])
    func `parses German relative ages`(text: String, seconds: Double) {
        #expect(FeedMerger.age(of: text) == seconds)
    }

    @Test(arguments: [
        ("hace 30 segundos", 30),
        ("hace 1 minuto", 60),
        ("hace 5 minutos", 300),
        ("hace 1 hora", 3600),
        ("hace 16 horas", 57600),
        ("hace 1 día", 86400),
        ("hace 3\u{a0}días", 259_200),
        ("hace 1 semana", 604_800),
        ("hace 2 semanas", 1_209_600),
        ("hace 1 mes", 2_592_000),
        ("hace 3 meses", 7_776_000),
        ("hace 1 año", 31_536_000),
        ("hace 2 años", 63_072_000),
        ("Emitido hace 2 horas", 7200),
        ("Estrenado hace 6 días", 518_400),
    ] as [(String, Double)])
    func `parses Spanish relative ages`(text: String, seconds: Double) {
        #expect(FeedMerger.age(of: text) == seconds)
    }

    @Test func `merges Spanish ages newest first`() {
        let videos = [video("aaaaaaaaaaa", "hace 2 semanas"), video("bbbbbbbbbbb", "hace 3 horas"), video("ccccccccccc", "hace 1 día")]
        #expect(FeedMerger.merge([videos], limit: 10).map(\.id.rawValue) == ["bbbbbbbbbbb", "ccccccccccc", "aaaaaaaaaaa"])
    }

    @Test(arguments: ["hace", "hace tres días", "Programado para el 20/10/26", "EN DIRECTO"])
    func `unknown Spanish age text yields nil`(text: String) {
        #expect(FeedMerger.age(of: text) == nil)
    }

    @Test(arguments: ["", "Scheduled for 10/20/26", "Geplant für 20.10.26", "vor", "vor drei Tagen", "LIVE"])
    func `unknown age text yields nil`(text: String) {
        #expect(FeedMerger.age(of: text) == nil)
    }

    private func video(_ id: String, _ published: String?) -> VideoSummary {
        VideoSummary(id: VideoID(id)!, title: id, channel: nil, duration: nil, viewCount: nil, published: published, thumbnail: nil)
    }

    @Test func `merges channels newest first, unknown ages last, duplicates removed`() {
        let channelA = [video("aaaaaaaaaaa", "2 days ago"), video("bbbbbbbbbbb", "3 weeks ago")]
        let channelB = [video("ccccccccccc", "5 hours ago"), video("ddddddddddd", nil), video("aaaaaaaaaaa", "2 days ago")]
        let merged = FeedMerger.merge([channelA, channelB], limit: 10)
        #expect(merged.map(\.id.rawValue) == ["ccccccccccc", "aaaaaaaaaaa", "bbbbbbbbbbb", "ddddddddddd"])
    }

    @Test func `merge keeps only the newest videos up to the limit`() {
        let videos = [video("aaaaaaaaaaa", "1 day ago"), video("bbbbbbbbbbb", "1 hour ago"), video("ccccccccccc", "1 year ago")]
        #expect(FeedMerger.merge([videos], limit: 2).map(\.id.rawValue) == ["bbbbbbbbbbb", "aaaaaaaaaaa"])
    }

    @Test func `cache round-trips the feed and its fetch date`() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "feedcache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = FeedCache(directory: directory)
        #expect(cache.load() == nil)
        let snapshot = FeedSnapshot(fetchedAt: Date(timeIntervalSince1970: 1_800_000_000), items: [video("aaaaaaaaaaa", "1 day ago")])
        try cache.save(snapshot)
        #expect(cache.load() == snapshot)
    }

    @Test func `the cache keeps the channels, and one written without them still loads`() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "feedcache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = FeedCache(directory: directory)
        let snapshot = FeedSnapshot(fetchedAt: .now, items: [video("aaaaaaaaaaa", "1 day ago")], channels: ["A", "B"])
        try cache.save(snapshot)
        #expect(cache.load()?.channels == ["A", "B"])

        let file = directory.appending(path: "feed.json")
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
        var json = try #require(object as? [String: Any])
        json["channels"] = nil
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        let old = try #require(cache.load())
        #expect(old.items == snapshot.items)
        #expect(old.channels == nil)
        #expect(!old.isFresh(for: ["A", "B"]))
    }
}
