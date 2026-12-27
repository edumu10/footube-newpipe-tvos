import Foundation
import NaturalLanguage
import os

/// Chooses the title to show for each video. Originals in English or the device language stay as their
/// uploader wrote them; titles in other languages are shown in the device language, else in English,
/// else as uploaded, depending on the translations the video has. YouTube translates titles in every list (browse, search, related) into
/// the request language, and no list request can turn that off or name the original's language; only
/// per-video endpoints return the original. Lookup order: oEmbed (about 0.6 KB), then the WEB player's
/// `videoDetails.title` for videos oEmbed can't describe (embedding disabled, live or upcoming).
/// Found titles are kept in memory and in a Caches file (titles rarely change; a purged file only
/// costs lookups); a failed lookup keeps the list's title and is tried again next time. The English
/// title is looked up, and kept, only for videos that need it.
public actor OriginalTitles {
    public static let shared = OriginalTitles()

    /// Lookups in flight per call; channel pages and the feed (4 channels at a time) stay well under
    /// what YouTube answered without throttling in tests (349 lookups, 32 at a time).
    static let concurrency = 8
    /// Oldest entries are dropped beyond this (about 100 bytes each).
    static let capacity = 3000
    /// The WEB client version InnerTubeKit's list requests use.
    static let webClientVersion = "2.20260213.01.00"

    private let session: URLSession
    private let baseURL: URL
    private let file: URL?
    private let timeout: Duration
    private let listLanguage: String
    private let isForeign: @Sendable (String) -> Bool
    private let logger = Logger(subsystem: AppInfo.logSubsystem, category: "titles")
    /// Insertion order, oldest first, for eviction; `titles` holds the same keys.
    private var order: [VideoID] = []
    private var titles: [VideoID: String] = [:]
    /// English titles of videos in `titles`; the original where YouTube has no English one.
    private var englishTitles: [VideoID: String] = [:]
    private var loaded = false

    /// `file` nil keeps titles in memory only. `listLanguage` is the language code lists are
    /// requested in (nil: the device's); `isForeign` tells whether an original title needs a translation
    /// (nil: guessed from the text).
    public init(
        session: URLSession = .shared,
        baseURL: URL = URL(string: "https://www.youtube.com")!,
        file: URL? = URL.cachesDirectory.appending(path: "original-titles.json"),
        timeout: Duration = .seconds(5),
        listLanguage: String? = nil,
        isForeign: (@Sendable (String) -> Bool)? = nil,
    ) {
        self.session = session
        self.baseURL = baseURL
        self.file = file
        self.timeout = timeout
        let language = listLanguage ?? InnerTubeCatalog.requestLanguage
        self.listLanguage = language
        self.isForeign = isForeign ?? { Self.isForeign($0, listLanguage: language) }
    }

    /// True only for a title clearly in a language other than English and `listLanguage`. Short titles
    /// full of names are often guessed wrong; when in doubt a title stays as it is.
    static func isForeign(_ title: String, listLanguage: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(title)
        let guesses = recognizer.languageHypotheses(withMaximum: 5)
        let familiar = guesses.filter { ["en", listLanguage].contains(String($0.key.rawValue.prefix { $0 != "-" })) }
        return (guesses.values.max() ?? 0) >= 0.6 && familiar.values.reduce(0, +) < 0.2
    }

    /// `videos` in the same order, each with the title to show (see `OriginalTitles`).
    public func preferred(for videos: [VideoSummary]) async -> [VideoSummary] {
        loadIfNeeded()
        let missing = [VideoID](Set(videos.map(\.id).filter { titles[$0] == nil }))
        if !missing.isEmpty {
            let found = await lookUp(missing, with: Self.title)
            for (id, title) in found where titles[id] == nil {
                titles[id] = title
                order.append(id)
            }
            if !found.isEmpty {
                evictAndSave()
            }
        }
        let foreign = Set(videos.filter { video in titles[video.id].map(isForeign) ?? false }.map(\.id))
        await findEnglishTitles(for: videos.filter { foreign.contains($0.id) })
        return videos.map { video in
            guard let original = titles[video.id] else { return video }
            guard foreign.contains(video.id) else { return video.retitled(original) }
            // A list title that differs from the original is a translation into the device language.
            return original == video.title ? video.retitled(englishTitles[video.id] ?? original) : video
        }
    }

    /// Looks up the English titles still missing for those of `videos` (all foreign) that the list
    /// couldn't translate.
    private func findEnglishTitles(for videos: [VideoSummary]) async {
        guard listLanguage != "en" else { return }
        let missing = Set(videos.filter { titles[$0.id] == $0.title && englishTitles[$0.id] == nil }.map(\.id))
        guard !missing.isEmpty else { return }
        let found = await lookUp([VideoID](missing), with: Self.englishTitle)
        // An entry evicted meanwhile would leave an English title that nothing removes.
        for (id, title) in found where titles[id] != nil {
            englishTitles[id] = title
        }
        if !found.isEmpty {
            evictAndSave()
        }
    }

    private typealias Lookup = @Sendable (VideoID, URLSession, URL, Duration) async -> String?

    /// Titles for `ids` from `lookup`, at most `concurrency` at a time; failures are left out.
    private func lookUp(_ ids: [VideoID], with lookup: @escaping Lookup) async -> [VideoID: String] {
        let session = session
        let baseURL = baseURL
        let timeout = timeout
        return await withTaskGroup(of: (VideoID, String?).self) { group in
            var pending = ids.makeIterator()
            func enqueue() {
                guard let id = pending.next() else { return }
                group.addTask {
                    await (id, lookup(id, session, baseURL, timeout))
                }
            }
            for _ in 0 ..< Self.concurrency {
                enqueue()
            }
            var found: [VideoID: String] = [:]
            for await (id, title) in group {
                if let title {
                    found[id] = title
                } else {
                    logger.debug("no title found for \(id, privacy: .private(mask: .hash))")
                }
                enqueue()
            }
            return found
        }
    }

    @Sendable private static func title(of id: VideoID, session: URLSession, baseURL: URL, timeout: Duration) async -> String? {
        if let title = await oEmbedTitle(of: id, session: session, baseURL: baseURL, timeout: timeout) {
            return title
        }
        return await playerTitle(of: id, session: session, baseURL: baseURL, timeout: timeout)
    }

    static func oEmbedTitle(of id: VideoID, session: URLSession, baseURL: URL, timeout: Duration) async -> String? {
        var components = URLComponents(url: baseURL.appending(path: "oembed"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "url", value: "https://www.youtube.com/watch?v=\(id.rawValue)"),
            URLQueryItem(name: "format", value: "json"),
        ]
        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = Double(timeout.components.seconds)
        struct OEmbed: Decodable {
            let title: String?
        }
        return await fetch(request, session: session) { try JSONDecoder().decode(OEmbed.self, from: $0).title }
    }

    static func playerTitle(of id: VideoID, session: URLSession, baseURL: URL, timeout: Duration) async -> String? {
        guard let request = innerTubeRequest("player", id: id, baseURL: baseURL, timeout: timeout) else { return nil }
        struct Player: Decodable {
            struct Details: Decodable {
                let videoId: String?
                let title: String?
            }

            let videoDetails: Details?
        }
        return await fetch(request, session: session) { data in
            let details = try JSONDecoder().decode(Player.self, from: data).videoDetails
            // Without the matching ID the answer is about another video (or none), not this one.
            return details?.videoId == id.rawValue ? details?.title : nil
        }
    }

    /// A request in English about one video to InnerTube's `endpoint`, as the WEB client.
    private static func innerTubeRequest(_ endpoint: String, id: VideoID, baseURL: URL, timeout: Duration) -> URLRequest? {
        var components = URLComponents(url: baseURL.appending(path: "youtubei/v1/\(endpoint)"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "prettyPrint", value: "false")]
        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = Double(timeout.components.seconds)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        struct Body: Encodable {
            struct Context: Encodable {
                struct Client: Encodable {
                    let clientName = "WEB"
                    let clientVersion = OriginalTitles.webClientVersion
                    let hl = "en"
                }

                let client = Client()
            }

            let context = Context()
            let videoId: String
        }
        request.httpBody = try? JSONEncoder().encode(Body(videoId: id.rawValue))
        return request
    }

    /// The title on the English watch page: the English translation, or the original without one. The
    /// field mask cuts the answer from about 400 KB to the title alone.
    @Sendable private static func englishTitle(of id: VideoID, session: URLSession, baseURL: URL, timeout: Duration) async -> String? {
        guard var request = innerTubeRequest("next", id: id, baseURL: baseURL, timeout: timeout) else { return nil }
        request.setValue(
            "contents.twoColumnWatchNextResults.results.results.contents.videoPrimaryInfoRenderer.title",
            forHTTPHeaderField: "X-Goog-FieldMask",
        )
        return await fetch(request, session: session) { data in
            let contents = try JSONDecoder().decode(WatchPage.self, from: data)
                .contents.twoColumnWatchNextResults.results.results.contents
            return contents.compactMap(\.videoPrimaryInfoRenderer).first?.title.runs.map(\.text).joined()
        }
    }

    private struct WatchPage: Decodable {
        struct Contents: Decodable {
            let twoColumnWatchNextResults: Columns
        }

        struct Columns: Decodable {
            let results: Results
        }

        struct Results: Decodable {
            let results: Items
        }

        struct Items: Decodable {
            let contents: [Item]
        }

        struct Item: Decodable {
            let videoPrimaryInfoRenderer: Info?
        }

        struct Info: Decodable {
            let title: Title
        }

        struct Title: Decodable {
            let runs: [Run]
        }

        struct Run: Decodable {
            let text: String
        }

        let contents: Contents
    }

    /// `decode` applied to a 200 response; nil for any failure or an empty title.
    private static func fetch(_ request: URLRequest, session: URLSession, decode: (Data) throws -> String?) async -> String? {
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let title = try? decode(data)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else { return nil }
        return title
    }

    private struct Entry: Codable {
        let id: VideoID
        let title: String
        /// Absent until it was needed, and in files written before this field existed.
        let english: String?
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard let file, let data = try? Data(contentsOf: file),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return }
        for entry in entries where titles[entry.id] == nil {
            titles[entry.id] = entry.title
            englishTitles[entry.id] = entry.english
            order.append(entry.id)
        }
    }

    private func evictAndSave() {
        if order.count > Self.capacity {
            for id in order.prefix(order.count - Self.capacity) {
                titles[id] = nil
                englishTitles[id] = nil
            }
            order.removeFirst(order.count - Self.capacity)
        }
        guard let file else { return }
        let entries = order.compactMap { id in titles[id].map { Entry(id: id, title: $0, english: englishTitles[id]) } }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(entries).write(to: file, options: .atomic)
        } catch {
            logger.error("Couldn't save original titles: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension VideoSummary {
    /// The same video with another title.
    func retitled(_ title: String) -> VideoSummary {
        VideoSummary(id: id, title: title, channel: channel, duration: duration, viewCount: viewCount, published: published, thumbnail: thumbnail, isShort: isShort)
    }
}
