import Foundation

/// A playable source chosen for a video.
public struct ResolvedStream: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// HLS master playlist already filtered to decodable variants (VOD and live).
        /// Its `text` must be served to AVPlayer instead of the original master at `url`.
        case hls(HLSMasterPlaylist.Filtered)
        /// Single file containing H.264 video and AAC audio (fallback when no HLS is offered).
        case muxed(itag: Int, height: Int)
    }

    public let videoID: VideoID
    public let url: URL
    public let kind: Kind

    public init(videoID: VideoID, url: URL, kind: Kind) {
        self.videoID = videoID
        self.url = url
        self.kind = kind
    }

    /// Short human-readable description for diagnostics.
    public var summary: String {
        switch kind {
        case let .hls(filtered):
            "HLS, \(filtered.variantCount) H.264 variants up to \(filtered.maxHeight)p, \(filtered.iFramePlaylists.count) I-frame playlists"
        case let .muxed(itag, height): "muxed itag \(itag), \(height)p"
        }
    }
}

public enum ResolveError: Error, Hashable, Sendable {
    /// YouTube returned streams, but none this device can play.
    case noPlayableStream(detail: String)
    /// The video cannot be played (age restriction, private, region block, members only, unavailable).
    case unavailable(reason: String)
    /// Getting the video from YouTube failed at `step`.
    case extractionFailed(step: ExtractionStep = .other, reason: String)

    public var message: String {
        switch self {
        case let .noPlayableStream(detail): "No stream this Apple TV can play: \(detail)"
        case let .unavailable(reason): "Can't play this video: \(reason)."
        case let .extractionFailed(step, reason): "Extraction failed [\(step.rawValue)]: \(reason)"
        }
    }
}

/// The step of getting a video from YouTube that failed. Raw values appear in logs, Settings and the daily test.
public enum ExtractionStep: String, CaseIterable, Hashable, Sendable {
    /// YouTube couldn't be reached.
    case network
    /// YouTube answered, but not with a page or data the extractor understands.
    case page
    /// YouTube sent no video at all, as it does to addresses it takes for bots.
    case noVideo = "no-video"
    /// YouTube offered no HLS, and no single file to play instead.
    case noHLS = "no-hls"
    /// The links couldn't be deciphered.
    case decipher
    /// YouTube gave a link but refused to serve it (such as HTTP 403).
    case refused
    case other
}

public protocol StreamResolver: Sendable {
    func resolve(_ videoID: VideoID) async throws(ResolveError) -> ResolvedStream
}
