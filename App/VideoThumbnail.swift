import FooTubeCore
import SwiftUI

/// 16:9 thumbnail with duration badge and watch state. Not clipped: callers clip to `shape`.
struct VideoThumbnail: View {
    static let cornerRadius: CGFloat = 12
    static let shape = RoundedRectangle(cornerRadius: cornerRadius)
    /// Largest size shown (the tvOS long-press preview); smaller cards decode the same size, so one
    /// decode serves both.
    static let displaySize = CGSize(width: 640, height: 360)

    let video: VideoSummary
    /// Fraction watched 0...1, nil if never played.
    let progress: Double?
    let isWatched: Bool

    var body: some View {
        RemoteImage(url: video.thumbnail, size: Self.displaySize)
            .opacity(isWatched ? 0.6 : 1)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                if isWatched {
                    Label("Watched", systemImage: "checkmark")
                        .font(.caption2.bold())
                        .badgeStyle()
                }
            }
            .overlay(alignment: .bottomTrailing) {
                VStack(alignment: .trailing, spacing: 0) {
                    if let duration = video.duration {
                        Text(duration)
                            .font(.caption2.monospacedDigit())
                            .badgeStyle()
                    }
                    if let fraction = isWatched ? 1 : progress {
                        ProgressStripe(fraction: fraction)
                    }
                }
            }
    }
}

/// 16:9 thumbnail of a playlist with its number of videos. Not clipped, like `VideoThumbnail`.
struct PlaylistThumbnail: View {
    let playlist: PlaylistSummary

    var body: some View {
        RemoteImage(url: playlist.thumbnail, size: VideoThumbnail.displaySize)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay(alignment: .bottomTrailing) {
                if let count = playlist.videoCount {
                    Label {
                        Text(verbatim: count)
                    } icon: {
                        Image(systemName: "list.bullet")
                    }
                    .font(.caption2)
                    .badgeStyle()
                }
            }
    }
}

/// The long-press menu of a video: "Open <channel>" (when `onOpenChannel` is set), on tvOS the
/// playback queue, Add to / Remove from Watch Later, on tvOS Add to / Remove from Favorite Videos and,
/// in that row, Remove from Continue Watching (`onRemove`). In a playlist on tvOS, "Play List from Here"
/// comes first (`onPlayFromHere`).
struct VideoMenu: View {
    let video: VideoSummary
    let onOpenChannel: ((ChannelRef) -> Void)?
    var onRemove: (() -> Void)?
    var onPlayFromHere: (() -> Void)?

    @Environment(WatchLaterModel.self) private var watchLater

    var body: some View {
        if let onPlayFromHere {
            Button("Play List from Here", systemImage: "play.fill", action: onPlayFromHere)
        }
        if let channel = video.channel, let onOpenChannel {
            Button("Open \(channel.name ?? String(localized: "Channel"))", systemImage: "person.crop.rectangle") {
                onOpenChannel(channel)
            }
        }
        #if os(tvOS)
            QueueButtons(video: video)
        #endif
        if watchLater.contains(video.id) {
            Button("Remove from Watch Later", systemImage: "text.badge.minus") {
                watchLater.toggle(video)
            }
        } else {
            Button("Add to Watch Later", systemImage: "text.badge.plus") {
                watchLater.toggle(video)
            }
        }
        #if os(tvOS)
            FavoriteVideoButton(video: video)
        #endif
        if let onRemove {
            Button("Remove from Continue Watching", systemImage: "minus.circle", action: onRemove)
        }
    }
}

#if os(tvOS)
    /// Play Next and Add to Queue, or Remove from Queue once queued.
    private struct QueueButtons: View {
        let video: VideoSummary

        @Environment(QueueModel.self) private var queue

        var body: some View {
            if queue.videos.first?.id != video.id {
                Button("Play Next", systemImage: "text.insert") { queue.playNext(video) }
            }
            if queue.contains(video.id) {
                Button("Remove from Queue", systemImage: "minus.circle") { queue.remove(video.id) }
            } else {
                Button("Add to Queue", systemImage: "text.append") { queue.append(video) }
            }
        }
    }
#endif

extension WatchHistoryModel {
    /// The progress stripe for VoiceOver (a card's accessibility value); "Watched" is already a
    /// visible label.
    func progressDescription(for id: VideoID) -> Text {
        guard !isWatched(id), let fraction = progress(for: id) else {
            return Text(verbatim: "")
        }
        return Text("\(fraction, format: .percent.precision(.fractionLength(0))) watched")
    }
}

/// Thin red bar along the thumbnail bottom, like YouTube's resume indicator.
private struct ProgressStripe: View {
    let fraction: Double

    var body: some View {
        Rectangle()
            .fill(.white.opacity(0.4))
            .frame(height: 6)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(.red)
                    .scaleEffect(x: min(max(fraction, 0), 1), anchor: .leading)
            }
            .accessibilityHidden(true) // the card's accessibility value carries it
    }
}

private extension View {
    /// White text on a dark plate in every appearance (the default foreground turns black in light mode).
    func badgeStyle() -> some View {
        foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.black.opacity(0.75), in: .rect(cornerRadius: 6))
            .padding(8)
    }
}
