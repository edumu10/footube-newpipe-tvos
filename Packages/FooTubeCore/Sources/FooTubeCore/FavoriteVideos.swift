import Foundation

/// The videos marked as favorites, most recently marked first, one entry per video. Kept on this
/// device only: the sync Worker has no store for them.
///
/// Adding beyond `capacity` fails instead of dropping an old favorite: unlike Watch Later, this list
/// is meant to last. The limit is there because every list shares the small `UserDefaults` storage of
/// tvOS (see `SubscriptionStore`).
public struct FavoriteVideos {
    public enum Failure: Error, Hashable {
        /// The list already has `capacity` videos.
        case full
    }

    public static let capacity = 300

    private let defaults: UserDefaults
    private let key = "favoriteVideos.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Most recently marked first; unreadable data counts as empty.
    public func videos() -> [VideoSummary] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([VideoSummary].self, from: $0) } ?? []
    }

    /// Adds the video at the front; one that is already a favorite stays where it is. Its view count
    /// and age ("3 days ago") are left out, because they would soon be wrong.
    public func add(_ video: VideoSummary) throws {
        var videos = videos()
        guard !videos.contains(where: { $0.id == video.id }) else { return }
        guard videos.count < Self.capacity else { throw Failure.full }
        let favorite = VideoSummary(
            id: video.id,
            title: video.title,
            channel: video.channel,
            duration: video.duration,
            viewCount: nil,
            published: nil,
            thumbnail: video.thumbnail,
            isShort: video.isShort,
        )
        videos.insert(favorite, at: 0)
        try save(videos)
    }

    public func remove(_ id: VideoID) throws {
        try save(videos().filter { $0.id != id })
    }

    /// For `AppBackup`: the backup's videos go after the ones already here.
    func restore(_ backup: [VideoSummary]) throws -> AppBackup.Added {
        let (videos, added) = AppBackup.adding(backup, to: videos(), limit: Self.capacity)
        try save(videos)
        return added
    }

    private func save(_ videos: [VideoSummary]) throws {
        try defaults.set(JSONEncoder().encode(videos), forKey: key)
    }
}
