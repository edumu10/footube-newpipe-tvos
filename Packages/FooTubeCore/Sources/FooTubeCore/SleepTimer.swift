/// When playback stops by itself for the night. Chosen in the player each time and never stored.
public enum SleepTimer: CaseIterable, Sendable {
    case endOfVideo, thirtyMinutes, sixtyMinutes

    /// Time until playback stops; nil when the video's end decides.
    public var duration: Duration? {
        switch self {
        case .endOfVideo: nil
        case .thirtyMinutes: .seconds(30 * 60)
        case .sixtyMinutes: .seconds(60 * 60)
        }
    }

    /// Whether the choice still applies once the player has closed: a time runs on for the next video,
    /// the end of the closed video no longer comes.
    public var outlastsPlayer: Bool {
        duration != nil
    }

    /// What the player does when the time is up.
    public enum Action: Equatable, Sendable {
        case pause
        /// The video is over and the next one is loading or proposed: pausing would not hold that back.
        case close
        /// No video is open.
        case nothing
    }

    /// - Parameter isVideoOver: Whether the open video has ended or was stopped for the next one; nil without a video.
    public static func actionWhenDue(isVideoOver: Bool?) -> Action {
        switch isVideoOver {
        case nil: .nothing
        case true?: .close
        case false?: .pause
        }
    }
}
