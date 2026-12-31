import Foundation
import InnerTubeKit
import os

public struct ChannelRef: Codable, Hashable, Sendable {
    public let id: String
    public let name: String?

    public init(id: String, name: String?) {
        self.id = id
        self.name = name
    }
}

/// A video as shown in lists (search results, channel uploads, feed).
public struct VideoSummary: Identifiable, Codable, Hashable, Sendable {
    public let id: VideoID
    public let title: String
    public let channel: ChannelRef?
    public let duration: String?
    public let viewCount: String?
    public let published: String?
    public let thumbnail: URL?
    /// True when the channel tab linked this upload as a Short (`/shorts/…` or a Shorts lockup).
    public let isShort: Bool

    public init(
        id: VideoID,
        title: String,
        channel: ChannelRef?,
        duration: String?,
        viewCount: String?,
        published: String?,
        thumbnail: URL?,
        isShort: Bool = false,
    ) {
        self.id = id
        self.title = title
        self.channel = channel
        self.duration = duration
        self.viewCount = viewCount
        self.published = published
        self.thumbnail = thumbnail
        self.isShort = isShort
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, channel, duration, viewCount, published, thumbnail, isShort
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(VideoID.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        channel = try values.decodeIfPresent(ChannelRef.self, forKey: .channel)
        duration = try values.decodeIfPresent(String.self, forKey: .duration)
        viewCount = try values.decodeIfPresent(String.self, forKey: .viewCount)
        published = try values.decodeIfPresent(String.self, forKey: .published)
        thumbnail = try values.decodeIfPresent(URL.self, forKey: .thumbnail)
        isShort = try values.decodeIfPresent(Bool.self, forKey: .isShort) ?? false
    }

    /// A published full-length video: not a Short, live stream or upcoming premiere.
    public var isFullVideo: Bool {
        guard !isShort, let duration else { return false }
        let lower = duration.lowercased()
        guard !lower.contains("live"), !lower.contains("premiere"), !lower.contains("shorts") else { return false }
        let parts = lower.split(separator: ":").compactMap { Int($0) }
        guard (2 ... 3).contains(parts.count), parts.allSatisfy({ $0 >= 0 }) else { return false }
        return parts[0] < 60 || parts.count == 3
    }
}

public extension Array where Element: Identifiable {
    /// YouTube repeats some results across pages; SwiftUI lists need unique IDs.
    func appendingUnique(_ more: [Element]) -> [Element] {
        var seen = Set(map(\.id))
        return self + more.filter { seen.insert($0.id).inserted }
    }
}

/// A channel as shown in search results.
public struct ChannelSummary: Identifiable, Codable, Hashable, Sendable {
    /// Channel ID (`UC…`).
    public let id: String
    public let name: String
    public let handle: String?
    public let subscriberCount: String?
    public let videoCount: String?
    public let avatar: URL?

    public var ref: ChannelRef {
        ChannelRef(id: id, name: name)
    }
}

/// Opaque position for loading the next page.
public struct PageCursor: Hashable, Sendable {
    let token: String
    let visitorData: String?
    /// Channel continuation pages omit channel info; it is re-attached from here.
    var channel: ChannelRef?
}

public struct ResultsPage: Sendable {
    public let items: [VideoSummary]
    /// Channels among search results; empty for channel uploads (and so the feed).
    public let channels: [ChannelSummary]
    public let next: PageCursor?

    init(items: [VideoSummary], channels: [ChannelSummary] = [], next: PageCursor?) {
        self.items = items
        self.channels = channels
        self.next = next
    }
}

public enum CatalogError: Error, Hashable, Sendable {
    case requestFailed(String)

    public var message: String {
        switch self {
        case let .requestFailed(reason): "Couldn't load from YouTube: \(reason)"
        }
    }
}

public struct ChannelPage: Sendable {
    public let channel: ChannelRef
    public let avatar: URL?
    /// "@handle", as YouTube shows it.
    public let handle: String?
    public let subscriberCount: String?
    /// "1.2K videos", in the request language.
    public let videoCount: String?
    /// The channel's About text, trimmed; nil if empty.
    public let description: String?
    public let videos: ResultsPage
    /// Where the channel's playlists start; nil if it has no "Playlists" tab.
    public let playlists: PlaylistsCursor?
}

/// A chapter from the video description, for the player's chapter markers.
public struct Chapter: Hashable, Sendable {
    public let title: String
    /// Seconds from the start of the video.
    public let start: Double
    public let thumbnail: URL?
}

/// Jumps between chapters ordered by start.
public extension [Chapter] {
    /// The first chapter starting after `position`; nil in the last one.
    func next(after position: Double) -> Chapter? {
        first { $0.start > position }
    }

    /// The start of the current chapter or, within its first 3 seconds, the chapter before it.
    func previous(before position: Double) -> Chapter? {
        last { $0.start <= position - 3 } ?? first
    }
}

/// What the watch page adds to a video: its chapters, its channel and YouTube's related videos.
public struct VideoDetails: Sendable {
    /// Ordered by start, starts unique; empty when the video has no chapters.
    public let chapters: [Chapter]
    /// ID of the video's own channel.
    public let channelID: String?
    public let related: [VideoSummary]

    public init(chapters: [Chapter], channelID: String?, related: [VideoSummary]) {
        self.chapters = chapters
        self.channelID = channelID
        self.related = related
    }

    /// The video to propose after `current`: a related video that isn't `current`, isn't watched to
    /// the end, and has a duration (live streams and upcoming premieres have none). One from the
    /// video's own channel comes first: YouTube's related list without a login is largely generic
    /// popular videos.
    public func upNext(after current: VideoID, isWatched: (VideoID) -> Bool) -> VideoSummary? {
        let fitting = related.filter { $0.id != current && $0.duration != nil && !isWatched($0.id) }
        return fitting.first { channelID != nil && $0.channel?.id == channelID } ?? fitting.first
    }
}

public protocol Catalog: Sendable {
    func search(_ query: String) async throws(CatalogError) -> ResultsPage
    func moreSearchResults(_ cursor: PageCursor) async throws(CatalogError) -> ResultsPage
    /// Channel header plus the first page of its uploads ("Videos" tab), newest first.
    func channel(_ id: String) async throws(CatalogError) -> ChannelPage
    func moreChannelVideos(_ cursor: PageCursor) async throws(CatalogError) -> ResultsPage
    /// One page of a channel's playlists, series and podcasts, in the channel's order.
    func playlists(_ cursor: PlaylistsCursor) async throws(CatalogError) -> PlaylistsPage
    /// The first page of a playlist's videos, in the playlist's order.
    func playlistVideos(_ id: String) async throws(CatalogError) -> ResultsPage
    func morePlaylistVideos(_ cursor: PageCursor) async throws(CatalogError) -> ResultsPage
    /// Chapters and related videos of a video (YouTube's watch page).
    func details(_ id: VideoID) async throws(CatalogError) -> VideoDetails
    /// Search suggestions for what has been typed so far, most relevant first.
    func suggestions(_ query: String) async throws(CatalogError) -> [String]
}

/// Catalog backed by YouTube's InnerTube API via the vendored b5i/YouTubeKit (`InnerTubeKit`). YouTube
/// translates video titles in every list; `OriginalTitles` chooses the one to show.
public struct InnerTubeCatalog: Catalog {
    /// Thumbnails are downscaled for the A8: the smallest one at least this wide is used.
    static let preferredThumbnailWidth = 480
    static let preferredAvatarWidth = 240
    static let preferredChapterThumbnailWidth = 320

    private let logger = Logger(subsystem: AppInfo.logSubsystem, category: "catalog")

    private let titles: OriginalTitles

    public init(titles: OriginalTitles = .shared) {
        self.titles = titles
    }

    /// `page` with each video's title in the language to show (`OriginalTitles`).
    private func withPreferredTitles(_ page: ResultsPage) async -> ResultsPage {
        await ResultsPage(items: titles.preferred(for: page.items), channels: page.channels, next: page.next)
    }

    /// Code of the device's preferred language, e.g. `es`.
    static var requestLanguage: String {
        Locale.preferredLanguages.first.flatMap { Locale(identifier: $0).language.languageCode?.identifier } ?? "en"
    }

    /// YouTubeModel is a non-Sendable class; a fresh one per request keeps this type Sendable.
    /// Requests use the device's preferred language (dates, view counts and channel descriptions in the
    /// owner's language, e.g. `de-DE`) and region, falling back to `en-US`. `FeedMerger.age(of:)`
    /// parses English, German and Spanish relative ages.
    private static func model() -> YouTubeModel {
        let model = YouTubeModel()
        model.selectedLocale = "\(requestLanguage)-\(Locale.current.region?.identifier ?? "US")"
        return model
    }

    public func channel(_ id: String) async throws(CatalogError) -> ChannelPage {
        do {
            let model = Self.model()
            let header = try await ChannelInfosResponse.sendThrowingRequest(youtubeModel: model, data: [.browseId: id])
            // A channel without a "Videos" tab (only Shorts or live streams) has no uploads to list.
            var uploads = ChannelVideosResponse()
            if let params = header.requestParams[.videos] {
                uploads = try await ChannelVideosResponse.sendThrowingRequest(youtubeModel: model, data: [.browseId: id, .params: params])
            }
            let ref = ChannelRef(id: id, name: header.name ?? uploads.name)
            return await ChannelPage(
                channel: ref,
                avatar: Self.preferredThumbnail(header.avatarThumbnails, width: Self.preferredAvatarWidth),
                handle: Self.nonEmpty(header.handle),
                subscriberCount: header.subscriberCount,
                videoCount: Self.nonEmpty(header.videoCount),
                description: Self.nonEmpty(header.shortDescription),
                videos: withPreferredTitles(Self.page(uploads.videos, token: uploads.continuation, visitorData: nil, channel: ref, shortIDs: uploads.shortIDs)),
                playlists: header.requestParams[.playlists].map { .tab(channelID: id, params: $0) },
            )
        } catch {
            logger.error("channel \(id, privacy: .private(mask: .hash)) failed: \(error.localizedDescription, privacy: .public)")
            throw .requestFailed(error.localizedDescription)
        }
    }

    public func moreChannelVideos(_ cursor: PageCursor) async throws(CatalogError) -> ResultsPage {
        do {
            let response = try await ChannelVideosResponse.Continuation
                .sendThrowingRequest(youtubeModel: Self.model(), data: [.continuation: cursor.token])
            return await withPreferredTitles(Self.page(response.videos, token: response.continuation, visitorData: nil, channel: cursor.channel, shortIDs: response.shortIDs))
        } catch {
            logger.error("channel continuation failed: \(error.localizedDescription, privacy: .public)")
            throw .requestFailed(error.localizedDescription)
        }
    }

    public func playlists(_ cursor: PlaylistsCursor) async throws(CatalogError) -> PlaylistsPage {
        do {
            switch cursor {
            case let .tab(channelID, params):
                return try await ChannelPlaylistsResponse
                    .sendThrowingRequest(youtubeModel: Self.model(), data: [.browseId: channelID, .params: params]).page
            case let .next(token):
                return try await ChannelPlaylistsResponse.Continuation
                    .sendThrowingRequest(youtubeModel: Self.model(), data: [.continuation: token]).page
            }
        } catch {
            logger.error("playlists failed: \(error.localizedDescription, privacy: .public)")
            throw .requestFailed(error.localizedDescription)
        }
    }

    public func playlistVideos(_ id: String) async throws(CatalogError) -> ResultsPage {
        do {
            let response = try await PlaylistVideosResponse.sendThrowingRequest(youtubeModel: Self.model(), data: [.browseId: id])
            return await withPreferredTitles(Self.page(response.videos, token: response.continuation, visitorData: nil))
        } catch {
            logger.error("playlist \(id, privacy: .private(mask: .hash)) failed: \(error.localizedDescription, privacy: .public)")
            throw .requestFailed(error.localizedDescription)
        }
    }

    public func morePlaylistVideos(_ cursor: PageCursor) async throws(CatalogError) -> ResultsPage {
        do {
            let response = try await PlaylistVideosResponse.Continuation
                .sendThrowingRequest(youtubeModel: Self.model(), data: [.continuation: cursor.token])
            return await withPreferredTitles(Self.page(response.videos, token: response.continuation, visitorData: nil))
        } catch {
            logger.error("playlist continuation failed: \(error.localizedDescription, privacy: .public)")
            throw .requestFailed(error.localizedDescription)
        }
    }

    public func search(_ query: String) async throws(CatalogError) -> ResultsPage {
        do {
            let response = try await SearchResponse.sendThrowingRequest(youtubeModel: Self.model(), data: [.query: query])
            return await withPreferredTitles(Self.page(response.results, token: response.continuationToken, visitorData: response.visitorData))
        } catch {
            logger.error("search failed: \(error.localizedDescription, privacy: .public)")
            throw .requestFailed(error.localizedDescription)
        }
    }

    public func moreSearchResults(_ cursor: PageCursor) async throws(CatalogError) -> ResultsPage {
        var data: [HeadersList.AddQueryInfo.ContentTypes: String] = [.continuation: cursor.token]
        data[.visitorData] = cursor.visitorData
        do {
            let response = try await SearchResponse.Continuation.sendThrowingRequest(youtubeModel: Self.model(), data: data)
            return await withPreferredTitles(Self.page(response.results, token: response.continuationToken, visitorData: cursor.visitorData))
        } catch {
            logger.error("search continuation failed: \(error.localizedDescription, privacy: .public)")
            throw .requestFailed(error.localizedDescription)
        }
    }

    public func details(_ id: VideoID) async throws(CatalogError) -> VideoDetails {
        do {
            let response = try await MoreVideoInfosResponse.sendThrowingRequest(youtubeModel: Self.model(), data: [.query: id.rawValue])
            return await VideoDetails(
                chapters: Self.chapters(response.chapters ?? []),
                channelID: response.channel.flatMap { $0.channelId.isEmpty ? nil : $0.channelId },
                related: titles.preferred(for: Self.page(response.recommendedVideos, token: nil, visitorData: nil).items),
            )
        } catch {
            logger.error("details \(id, privacy: .private(mask: .hash)) failed: \(error.localizedDescription, privacy: .public)")
            throw .requestFailed(error.localizedDescription)
        }
    }

    public func suggestions(_ query: String) async throws(CatalogError) -> [String] {
        do {
            return try await AutoCompletionResponse.sendThrowingRequest(youtubeModel: Self.model(), data: [.query: query]).autoCompletionEntries
        } catch {
            logger.error("suggestions failed: \(error.localizedDescription, privacy: .public)")
            throw .requestFailed(error.localizedDescription)
        }
    }

    /// Chapters without a title or start are dropped; the rest are ordered by start, one per start.
    static func chapters(_ chapters: [MoreVideoInfosResponse.Chapter]) -> [Chapter] {
        var seen = Set<Int>()
        return chapters
            .compactMap { chapter -> (Int, Chapter)? in
                guard let start = chapter.startTimeSeconds, start >= 0,
                      let title = chapter.title, !title.isEmpty else { return nil }
                return (start, Chapter(title: title, start: Double(start), thumbnail: preferredThumbnail(chapter.thumbnail, width: preferredChapterThumbnailWidth)))
            }
            .sorted { $0.0 < $1.0 }
            .filter { seen.insert($0.0).inserted }
            .map(\.1)
    }

    static func page(
        _ results: [any YTSearchResult],
        token: String?,
        visitorData: String?,
        channel: ChannelRef? = nil,
        shortIDs: Set<String> = [],
    ) -> ResultsPage {
        ResultsPage(
            items: results.compactMap { ($0 as? YTVideo).flatMap { summary($0, channel: channel, isShort: shortIDs.contains($0.videoId)) } },
            channels: [].appendingUnique(results.compactMap { ($0 as? YTChannel).flatMap { channelSummary($0) } }),
            next: token.map { PageCursor(token: $0, visitorData: visitorData, channel: channel) },
        )
    }

    /// `channel` fills in the channel when the result has none (channel tabs and their continuations).
    /// Members-only videos are dropped: they don't play without a member's Google login.
    static func summary(_ video: YTVideo, channel: ChannelRef? = nil, isShort: Bool = false) -> VideoSummary? {
        guard video.memberOnly != true, let id = VideoID(video.videoId) else { return nil }
        return VideoSummary(
            id: id,
            title: video.title ?? "",
            channel: video.channel.map { ChannelRef(id: $0.channelId, name: $0.name) } ?? channel,
            duration: video.timeLength.flatMap { $0.isEmpty ? nil : $0 },
            viewCount: video.viewCount,
            published: video.timePosted,
            thumbnail: preferredThumbnail(video.thumbnails, width: preferredThumbnailWidth),
            isShort: isShort,
        )
    }

    /// Channels without an ID or any name to show are dropped.
    static func channelSummary(_ channel: YTChannel) -> ChannelSummary? {
        guard !channel.channelId.isEmpty, let name = channel.name ?? channel.handle, !name.isEmpty else { return nil }
        return ChannelSummary(
            id: channel.channelId,
            name: name,
            handle: channel.handle,
            subscriberCount: channel.subscriberCount,
            videoCount: channel.videoCount,
            avatar: preferredThumbnail(channel.thumbnails, width: preferredAvatarWidth),
        )
    }

    /// `text` without surrounding whitespace; nil if nothing is left.
    static func nonEmpty(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Smallest thumbnail at least `width` wide, else the largest available.
    static func preferredThumbnail(_ thumbnails: [YTThumbnail], width: Int) -> URL? {
        let byWidth = thumbnails.sorted { ($0.width ?? 0) < ($1.width ?? 0) }
        return (byWidth.first { ($0.width ?? 0) >= width } ?? byWidth.last)?.url
    }
}

/// A channel's "Videos" tab, decoded by InnerTubeKit's `ChannelInfosResponse` plus the "Members only"
/// badge: InnerTubeKit's lockup decoder (`YTVideo.decodeLockupJSON`, used for channel tabs) never sets
/// `YTVideo.memberOnly`, so the badge is read from the raw lockups here.
struct ChannelVideosResponse: YouTubeResponse {
    static var headersType: HeaderTypes {
        ChannelInfosResponse.headersType
    }

    static var parametersValidationList: ValidationList {
        ChannelInfosResponse.parametersValidationList
    }

    var name: String?
    var videos: [YTVideo] = []
    var continuation: String?
    var shortIDs: Set<String> = []

    static func decodeJSON(json: JSON) -> ChannelVideosResponse {
        let channel = ChannelInfosResponse.decodeJSON(json: json)
        let tab = channel.channelContentStore[.videos] as? ChannelInfosResponse.Videos
        return ChannelVideosResponse(
            name: channel.name,
            videos: markingMembersOnly(tab?.items ?? [], in: lockups(in: json)),
            continuation: channel.channelContentContinuationStore[.videos] ?? nil,
            shortIDs: shortVideoIDs(in: json),
        )
    }

    /// A further page of the "Videos" tab.
    struct Continuation: YouTubeResponse {
        static var headersType: HeaderTypes {
            ChannelInfosResponse.ContentContinuation<ChannelInfosResponse.Videos>.headersType
        }

        static var parametersValidationList: ValidationList {
            ChannelInfosResponse.ContentContinuation<ChannelInfosResponse.Videos>.parametersValidationList
        }

        var videos: [YTVideo] = []
        var continuation: String?
        var shortIDs: Set<String> = []

        static func decodeJSON(json: JSON) -> Continuation {
            let page = ChannelInfosResponse.Videos.decodeContinuation(json: json)
            return Continuation(
                videos: markingMembersOnly(page.contents?.items ?? [], in: lockups(in: json)),
                continuation: page.newContinuationToken,
                shortIDs: shortVideoIDs(in: json),
            )
        }
    }

    /// The videos among `results`, with `memberOnly` set on those whose lockup carries the badge.
    static func markingMembersOnly(_ results: [any YTSearchResult], in lockups: [JSON]) -> [YTVideo] {
        let membersOnly = membersOnlyVideoIDs(in: lockups)
        return results.compactMap { result in
            guard var video = result as? YTVideo else { return nil }
            if membersOnly.contains(video.videoId) {
                video.memberOnly = true
            }
            return video
        }
    }

    /// IDs of the lockups that carry a "Members only" badge.
    private static func membersOnlyVideoIDs(in lockups: [JSON]) -> Set<String> {
        Set(lockups.compactMap { lockup -> String? in
            let rows = lockup["metadata", "lockupMetadataViewModel", "metadata", "contentMetadataViewModel", "metadataRows"].arrayValue
            let badges = rows.flatMap { $0["badges"].arrayValue }
            return badges.contains { $0["badgeViewModel", "badgeStyle"].string == "BADGE_MEMBERS_ONLY" } ? lockup["contentId"].string : nil
        })
    }

    /// IDs of lockups in a channel tab (or its continuation) that link to Shorts. YouTube marks them
    /// with `/shorts/…`, a `reelWatchEndpoint`, a Shorts content type or a Shorts duration badge.
    private static func shortVideoIDs(in json: JSON) -> Set<String> {
        Set(lockups(in: json).compactMap { lockup -> String? in
            let command = lockup["rendererContext", "commandContext", "onTap", "innertubeCommand"]
            let url = command["commandMetadata", "webCommandMetadata", "url"].string?.lowercased() ?? ""
            let badgeTexts = lockup["contentImage", "thumbnailViewModel", "overlays"].arrayValue
                .flatMap { $0["thumbnailBottomOverlayViewModel", "badges"].arrayValue }
                .compactMap { $0["thumbnailBadgeViewModel", "text"].string?.lowercased() }
            let isShort = url.contains("/shorts/")
                || command["reelWatchEndpoint"].exists()
                || lockup["contentType"].string == "LOCKUP_CONTENT_TYPE_SHORTS"
                || badgeTexts.contains { $0.contains("shorts") || $0.contains("kurzvideo") }
            return isShort ? lockup["contentId"].string : nil
        })
    }

    /// Video lockups of the "Videos" tab (first page or continuation).
    private static func lockups(in json: JSON) -> [JSON] {
        let tabItems = json["contents", "twoColumnBrowseResultsRenderer", "tabs"].arrayValue
            .flatMap { $0["tabRenderer", "content", "richGridRenderer", "contents"].arrayValue }
        let continuationItems = json["onResponseReceivedActions"].arrayValue
            .flatMap { $0["appendContinuationItemsAction", "continuationItems"].arrayValue }
        return (tabItems + continuationItems).map { $0["richItemRenderer", "content", "lockupViewModel"] }
    }
}
