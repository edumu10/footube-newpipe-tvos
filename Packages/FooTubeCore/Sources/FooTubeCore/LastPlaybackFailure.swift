import Foundation

/// The last video that couldn't be loaded, for the technical detail in Settings.
public struct PlaybackFailure: Codable, Hashable, Sendable {
    /// Longest detail that fits next to the Settings rows.
    public static let detailLimit = 160

    public let videoID: VideoID
    public let date: Date
    public let detail: String

    public init(videoID: VideoID, date: Date, error: ResolveError) {
        self.videoID = videoID
        self.date = date
        detail = String(error.message.prefix(Self.detailLimit))
    }
}

/// Keeps the last failure on this device only.
public struct LastPlaybackFailure {
    private let defaults: UserDefaults
    private let key = "lastPlaybackFailure.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Unreadable data counts as none.
    public func load() -> PlaybackFailure? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(PlaybackFailure.self, from: $0) }
    }

    public func save(_ failure: PlaybackFailure) {
        guard let data = try? JSONEncoder().encode(failure) else { return }
        defaults.set(data, forKey: key)
    }
}
