import Foundation

/// Subscriptions leave out videos shorter than this. The raw value is in minutes.
public enum MinimumDuration: Int, CaseIterable, Sendable {
    case off = 0
    case oneMinute = 1
    case twoMinutes = 2
    case fiveMinutes = 5

    /// The choice after this one, starting over after the last.
    public var next: MinimumDuration {
        Self.allCases.first { $0.rawValue > rawValue } ?? .off
    }

    /// The videos to list for a filter. A channel chosen by itself shows everything it has, and so do
    /// live streams, premieres and anything else without a known duration.
    public func videos(_ videos: [VideoSummary], for filter: FeedFilter) -> [VideoSummary] {
        if self == .off {
            return videos
        }
        if case .channel = filter {
            return videos
        }
        return videos.filter { video in video.seconds.map { $0 >= rawValue * 60 } ?? true }
    }
}

public extension VideoSummary {
    /// The duration YouTube shows ("4:05", "1:02:03") in seconds; nil if it isn't a time ("LIVE").
    var seconds: Int? {
        guard let parts = duration?.split(separator: ":", omittingEmptySubsequences: false).map({ Int($0) }),
              (2 ... 3).contains(parts.count) else { return nil }
        return parts.reduce(0) { total, part in
            guard let total, let part, part >= 0 else { return nil }
            return total * 60 + part
        }
    }
}
