import Foundation

/// The videos to play one after another, next one first, one entry per video. Kept on this device only.
public struct PlaybackQueue {
    public static let limit = 200

    private let defaults: UserDefaults
    private let key = "playbackQueue.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Unreadable data counts as empty.
    public func videos() -> [VideoSummary] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([VideoSummary].self, from: $0) } ?? []
    }

    /// Adds the video at the end; one already queued keeps its place. A full queue stays as it is.
    public func append(_ video: VideoSummary) {
        let queued = videos()
        guard queued.count < Self.limit, !queued.contains(where: { $0.id == video.id }) else { return }
        save(queued + [video])
    }

    /// Puts the video first, moving it there if already queued. A full queue drops its last video.
    public func playNext(_ video: VideoSummary) {
        playNext([video])
    }

    /// Puts the videos first, in this order, before the ones already queued. A full queue drops its last videos.
    public func playNext(_ first: [VideoSummary]) {
        let queued: [VideoSummary] = [].appendingUnique(first + videos())
        save(Array(queued.prefix(Self.limit)))
    }

    public func remove(_ id: VideoID) {
        save(videos().filter { $0.id != id })
    }

    public func clear() {
        defaults.removeObject(forKey: key)
    }

    /// For `AppBackup`: the backup's videos go after the ones already here.
    func restore(_ backup: [VideoSummary]) -> AppBackup.Added {
        let (videos, added) = AppBackup.adding(backup, to: videos(), limit: Self.limit)
        save(videos)
        return added
    }

    private func save(_ videos: [VideoSummary]) {
        guard let data = try? JSONEncoder().encode(videos) else { return }
        defaults.set(data, forKey: key)
    }
}
