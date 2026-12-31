import Foundation
import InnerTubeKit

/// A playlist, series or podcast as a channel lists it.
public struct PlaylistSummary: Identifiable, Hashable, Sendable {
    /// Playlist ID (`PL…`), without the `VL` prefix of browse requests.
    public let id: String
    public let title: String
    /// "32 videos" or "5 episodes", in the request language.
    public let videoCount: String?
    public let thumbnail: URL?

    public init(id: String, title: String, videoCount: String?, thumbnail: URL?) {
        self.id = id
        self.title = title
        self.videoCount = videoCount
        self.thumbnail = thumbnail
    }
}

/// Opaque position in a channel's playlists.
public enum PlaylistsCursor: Hashable, Sendable {
    /// The start of the channel's "Playlists" tab.
    case tab(channelID: String, params: String)
    case next(token: String)
}

public struct PlaylistsPage: Sendable {
    public let items: [PlaylistSummary]
    public let next: PlaylistsCursor?
}

/// A channel's "Playlists" tab. Decoded here because InnerTubeKit's lockup decoder
/// (`YTPlaylist.decodeLockupJSON`) leaves out series and podcasts, which YouTube lists in the same tab.
struct ChannelPlaylistsResponse: YouTubeResponse {
    static var headersType: HeaderTypes {
        ChannelInfosResponse.headersType
    }

    static var parametersValidationList: ValidationList {
        ChannelInfosResponse.parametersValidationList
    }

    var page = PlaylistsPage(items: [], next: nil)

    static func decodeJSON(json: JSON) -> ChannelPlaylistsResponse {
        let items = json["contents", "twoColumnBrowseResultsRenderer", "tabs"].arrayValue
            .flatMap { $0["tabRenderer", "content", "sectionListRenderer", "contents"].arrayValue }
            .flatMap { $0["itemSectionRenderer", "contents"].arrayValue }
            .flatMap { $0["gridRenderer", "items"].arrayValue }
        return ChannelPlaylistsResponse(page: page(items))
    }

    /// A further page of the "Playlists" tab.
    struct Continuation: YouTubeResponse {
        static var headersType: HeaderTypes {
            ChannelInfosResponse.ContentContinuation<ChannelInfosResponse.Playlists>.headersType
        }

        static var parametersValidationList: ValidationList {
            ChannelInfosResponse.ContentContinuation<ChannelInfosResponse.Playlists>.parametersValidationList
        }

        var page = PlaylistsPage(items: [], next: nil)

        static func decodeJSON(json: JSON) -> Continuation {
            let items = json["onResponseReceivedActions"].arrayValue
                .flatMap { $0["appendContinuationItemsAction", "continuationItems"].arrayValue }
            return Continuation(page: ChannelPlaylistsResponse.page(items))
        }
    }

    /// Grid items: playlist lockups, then the token of the next page if there is one.
    private static func page(_ items: [JSON]) -> PlaylistsPage {
        let token = items.compactMap { $0["continuationItemRenderer", "continuationEndpoint", "continuationCommand", "token"].string }.last
        return PlaylistsPage(
            items: items.compactMap { summary($0["lockupViewModel"]) },
            next: token.map { PlaylistsCursor.next(token: $0) },
        )
    }

    private static let contentTypes: Set<String> = [
        "LOCKUP_CONTENT_TYPE_PLAYLIST", "LOCKUP_CONTENT_TYPE_SHOW", "LOCKUP_CONTENT_TYPE_PODCAST",
    ]

    private static func summary(_ lockup: JSON) -> PlaylistSummary? {
        guard let type = lockup["contentType"].string, contentTypes.contains(type),
              let id = lockup["contentId"].string, !id.isEmpty,
              let title = InnerTubeCatalog.nonEmpty(lockup["metadata", "lockupMetadataViewModel", "title", "content"].string) else { return nil }
        let image = lockup["contentImage", "collectionThumbnailViewModel", "primaryThumbnail", "thumbnailViewModel"]
        let badges = image["overlays"].arrayValue.flatMap { $0["thumbnailOverlayBadgeViewModel", "thumbnailBadges"].arrayValue }
        var thumbnails: [YTThumbnail] = []
        YTThumbnail.appendThumbnails(json: image, thumbnailList: &thumbnails)
        return PlaylistSummary(
            id: id,
            title: title,
            videoCount: badges.compactMap { InnerTubeCatalog.nonEmpty($0["thumbnailBadgeViewModel", "text"].string) }.first,
            thumbnail: InnerTubeCatalog.preferredThumbnail(thumbnails, width: InnerTubeCatalog.preferredThumbnailWidth),
        )
    }
}

/// A playlist's videos, decoded by InnerTubeKit plus the "Members only" badge (see `ChannelVideosResponse`).
struct PlaylistVideosResponse: YouTubeResponse {
    static var headersType: HeaderTypes {
        PlaylistInfosResponse.headersType
    }

    static var parametersValidationList: ValidationList {
        PlaylistInfosResponse.parametersValidationList
    }

    var videos: [YTVideo] = []
    var continuation: String?

    static func decodeJSON(json: JSON) -> PlaylistVideosResponse {
        let playlist = PlaylistInfosResponse.decodeJSON(json: json)
        let lockups = json["contents", "twoColumnBrowseResultsRenderer", "tabs"].arrayValue
            .flatMap { $0["tabRenderer", "content", "sectionListRenderer", "contents"].arrayValue }
            .flatMap { $0["itemSectionRenderer", "contents"].arrayValue }
            .map { $0["lockupViewModel"] }
        return PlaylistVideosResponse(
            videos: ChannelVideosResponse.markingMembersOnly(playlist.results, in: lockups),
            continuation: playlist.continuationToken,
        )
    }

    /// A further page of the playlist.
    struct Continuation: YouTubeResponse {
        static var headersType: HeaderTypes {
            PlaylistInfosResponse.Continuation.headersType
        }

        static var parametersValidationList: ValidationList {
            PlaylistInfosResponse.Continuation.parametersValidationList
        }

        var videos: [YTVideo] = []
        var continuation: String?

        static func decodeJSON(json: JSON) -> Continuation {
            let page = PlaylistInfosResponse.Continuation.decodeJSON(json: json)
            let lockups = json["onResponseReceivedActions"].arrayValue
                .flatMap { $0["appendContinuationItemsAction", "continuationItems"].arrayValue }
                .map { $0["lockupViewModel"] }
            return Continuation(
                videos: ChannelVideosResponse.markingMembersOnly(page.results, in: lockups),
                continuation: page.continuationToken,
            )
        }
    }
}
