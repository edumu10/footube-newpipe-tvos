import Foundation

/// The recent uploads of a feed, picked once per snapshot, to mark the channels that have one the user
/// hasn't watched.
public struct NewVideos: Sendable {
    /// Oldest age marked. Without a limit nearly every channel would have an unwatched video.
    static let maxAge: Double = 7 * 86400

    private let recent: [(video: VideoID, channel: String)]

    public init(_ snapshot: FeedSnapshot?) {
        recent = (snapshot?.items ?? []).compactMap { video in
            guard let channel = video.channel, let published = video.published,
                  let age = FeedMerger.age(of: published), age <= Self.maxAge else { return nil }
            return (video.id, channel.id)
        }
    }

    /// Channels with at least one recent video that isn't watched.
    public func channelIDs(isWatched: (VideoID) -> Bool) -> Set<String> {
        var ids: Set<String> = []
        for (video, channel) in recent where !ids.contains(channel) && !isWatched(video) {
            ids.insert(channel)
        }
        return ids
    }
}
