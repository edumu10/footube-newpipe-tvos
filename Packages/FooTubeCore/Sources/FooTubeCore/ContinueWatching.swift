import Foundation

/// Started and unfinished videos, picked from the watch history. Only what the user took out of the
/// row is kept here, on this device: the history itself (position, watched mark, sync) is untouched.
public struct ContinueWatching {
    public static let limit = 10
    /// Marks kept, newest first; older videos have long left the row.
    static let capacity = 100

    private let defaults: UserDefaults
    private let key = "continueWatchingRemoved.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Removed videos with the date of the playback they were removed after.
    public func removed() -> [VideoID: Date] {
        let stored = defaults.dictionary(forKey: key) as? [String: Double] ?? [:]
        let pairs = stored.compactMap { id, seconds in
            VideoID(id).map { ($0, Date(timeIntervalSince1970: seconds)) }
        }
        return Dictionary(pairs) { first, _ in first }
    }

    /// Takes the video out of the row until it is played again.
    public func remove(_ entry: WatchEntry) {
        var marks = removed()
        marks[entry.videoID] = entry.updatedAt
        save(marks)
    }

    /// For `AppBackup`: the later mark of each video.
    func restore(_ backup: [String: Date]) {
        let marks = backup.compactMap { id, date in VideoID(id).map { ($0, date) } }
        save(removed().merging(marks, uniquingKeysWith: max))
    }

    private func save(_ marks: [VideoID: Date]) {
        let newest = marks.sorted { $0.value > $1.value }.prefix(Self.capacity)
        defaults.set(Dictionary(uniqueKeysWithValues: newest.map { ($0.key.rawValue, $0.value.timeIntervalSince1970) }), forKey: key)
    }

    public func clear() {
        defaults.removeObject(forKey: key)
    }

    /// The first `limit` of `recent` (most recently played first) that have a position to resume and
    /// weren't watched to the end, without the removed ones.
    public static func videos(
        _ recent: [VideoSummary],
        removed: [VideoID: Date],
        entry: (VideoID) -> WatchEntry?,
    ) -> [VideoSummary] {
        var videos: [VideoSummary] = []
        for video in recent {
            guard videos.count < limit else { break }
            guard let entry = entry(video.id), !entry.watched, entry.resumePosition != nil else { continue }
            if let mark = removed[video.id], entry.updatedAt <= mark {
                continue
            }
            videos.append(video)
        }
        return videos
    }
}
