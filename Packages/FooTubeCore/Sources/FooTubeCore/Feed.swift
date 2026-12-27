import Foundation
import os

/// Latest uploads across subscriptions, newest first.
public struct FeedSnapshot: Codable, Hashable, Sendable {
    public let fetchedAt: Date
    /// The newest uploads overall, then older ones kept so that every channel can be shown alone.
    public let items: [VideoSummary]

    public init(fetchedAt: Date, items: [VideoSummary]) {
        self.fetchedAt = fetchedAt
        self.items = items
    }

    /// The videos to list for one channel, or for all of them (nil): the newest `FeedService.limit`.
    public func videos(from channelID: String?) -> [VideoSummary] {
        guard let channelID else { return Array(items.prefix(FeedService.limit)) }
        return items.filter { $0.channel?.id == channelID }
    }
}

public struct FeedService: Sendable {
    /// Channels fetched in parallel; keeps the A8 and YouTube rate limits comfortable.
    static let maxConcurrentChannels = 4
    /// Videos in the combined feed.
    static let limit = 120
    /// Uploads kept of every channel, however old: with many subscriptions the combined feed only
    /// reaches back a few days, and a channel that posts less often would look empty.
    static let perChannel = 12

    private let catalog: any Catalog
    private let logger = Logger(subsystem: AppInfo.logSubsystem, category: "feed")

    public init(catalog: any Catalog) {
        self.catalog = catalog
    }

    /// Fetches the first uploads page of every channel, at most `maxConcurrentChannels` at a time.
    /// A channel that fails keeps its videos from `previous` (logged). Returns nil only if every
    /// channel failed. Equal ages are ordered by channel order, not by network completion.
    public func refresh(_ channels: [ChannelRef], previous: FeedSnapshot? = nil) async -> FeedSnapshot? {
        await refreshWithAvatars(channels, previous: previous).snapshot
    }

    /// `refresh`, plus the avatars the channel pages carried, by channel ID: channels imported from a
    /// backup have none yet.
    public func refreshWithAvatars(
        _ channels: [ChannelRef],
        previous: FeedSnapshot? = nil,
    ) async -> (snapshot: FeedSnapshot?, avatars: [String: URL]) {
        var avatars: [String: URL] = [:]
        var pages = [[VideoSummary]](repeating: [], count: channels.count)
        var failures = 0
        await withTaskGroup(of: (Int, ChannelPage?).self) { group in
            var pending = channels.enumerated().makeIterator()
            func enqueue() {
                guard let (index, channel) = pending.next() else { return }
                group.addTask { [catalog, logger] in
                    do throws(CatalogError) {
                        return try await (index, catalog.channel(channel.id))
                    } catch {
                        logger.error("\(channel.id, privacy: .private(mask: .hash)): \(error.message, privacy: .public)")
                        return (index, nil)
                    }
                }
            }
            for _ in 0 ..< Self.maxConcurrentChannels {
                enqueue()
            }
            for await (index, page) in group {
                if let page {
                    pages[index] = page.videos.items
                    avatars[channels[index].id] = page.avatar
                } else {
                    failures += 1
                    pages[index] = previous?.items.filter { $0.channel?.id == channels[index].id } ?? []
                }
                enqueue()
            }
        }
        logger.info("refreshed \(channels.count) channels, \(failures) failed")
        guard failures < channels.count || channels.isEmpty else { return (nil, avatars) }
        return (FeedSnapshot(fetchedAt: .now, items: FeedMerger.merge(pages, limit: Self.limit, perChannel: Self.perChannel)), avatars)
    }
}

enum FeedMerger {
    /// Newest first by parsed age; unknown ages keep their order at the end; duplicates dropped.
    /// Keeps the newest `limit` videos, plus the first `perChannel` of every page.
    static func merge(_ pages: [[VideoSummary]], limit: Int, perChannel: Int = 0) -> [VideoSummary] {
        let kept = Set(pages.flatMap { $0.prefix(perChannel).map(\.id) })
        let unique = [VideoSummary]().appendingUnique(pages.flatMap(\.self))
        return unique.enumerated()
            .sorted { lhs, rhs in
                let left = age(of: lhs.element.published ?? "") ?? .infinity
                let right = age(of: rhs.element.published ?? "") ?? .infinity
                return left == right ? lhs.offset < rhs.offset : left < right
            }
            .map(\.element)
            .enumerated()
            .filter { $0.offset < limit || kept.contains($0.element.id) }
            .map(\.element)
    }

    /// Seconds since publishing from YouTube's English, German or Spanish relative text ("3 days ago",
    /// "Streamed 2 hours ago", "vor 3 Tagen", "vor 2 Tagen gestreamt", "Premiere vor 6 Tagen",
    /// "hace 3 días", "Emitido hace 2 horas").
    static func age(of text: String) -> Double? {
        let words = text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        let count: Double?
        let unit: String
        if let ago = words.lastIndex(of: "ago"), ago >= 2 {
            count = Double(words[ago - 2])
            unit = words[ago - 1]
        } else if let prefix = words.firstIndex(where: { $0 == "vor" || $0 == "hace" }), prefix + 2 < words.count {
            count = Double(words[prefix + 1])
            unit = words[prefix + 2]
        } else {
            return nil
        }
        guard let count, let seconds = unitSeconds[unit] else { return nil }
        return seconds * count
    }

    private static let unitSeconds: [String: Double] = [
        "second": 1, "seconds": 1, "sekunde": 1, "sekunden": 1, "segundo": 1, "segundos": 1,
        "minute": 60, "minutes": 60, "minuten": 60, "minuto": 60, "minutos": 60,
        "hour": 3600, "hours": 3600, "stunde": 3600, "stunden": 3600, "hora": 3600, "horas": 3600,
        "day": 86400, "days": 86400, "tag": 86400, "tagen": 86400, "día": 86400, "días": 86400,
        "week": 7 * 86400, "weeks": 7 * 86400, "woche": 7 * 86400, "wochen": 7 * 86400,
        "semana": 7 * 86400, "semanas": 7 * 86400,
        "month": 30 * 86400, "months": 30 * 86400, "monat": 30 * 86400, "monaten": 30 * 86400,
        "mes": 30 * 86400, "meses": 30 * 86400,
        "year": 365 * 86400, "years": 365 * 86400, "jahr": 365 * 86400, "jahren": 365 * 86400,
        "año": 365 * 86400, "años": 365 * 86400,
    ]
}

/// Last feed on disk so the Subscriptions tab shows instantly on launch.
public struct FeedCache: Sendable {
    private let file: URL

    public init(directory: URL = URL.cachesDirectory) {
        file = directory.appending(path: "feed.json")
    }

    public func load() -> FeedSnapshot? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(FeedSnapshot.self, from: data)
    }

    public func save(_ snapshot: FeedSnapshot) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
    }
}
