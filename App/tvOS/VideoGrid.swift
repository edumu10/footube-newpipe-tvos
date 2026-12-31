import FooTubeCore
import SwiftUI

/// Grid of video cards (tvOS lockups). Selecting plays; long press opens a menu with "Open <channel>"
/// (when `onOpenChannel` is set) and Add to / Remove from Watch Later and Favorite Videos. `onReachEnd`
/// is called when the last card appears, for paging. Put it in a scroll view with `.scrollClipDisabled()`
/// so focused cards can lift past its edges.
struct VideoGrid: View {
    let videos: [VideoSummary]
    var onReachEnd: (() -> Void)?
    var onOpenChannel: ((ChannelRef) -> Void)?
    /// Called when a card is played.
    var onPlay: (() -> Void)?
    /// Adds "Play List from Here" to the long-press menu.
    var onPlayFromHere: ((VideoSummary) -> Void)?

    /// Wide gaps leave room for the focused card's lift and shadow.
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 48), count: 4)

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 64) {
            ForEach(videos) { video in
                VideoGridCell(video: video, onOpenChannel: onOpenChannel, onPlay: onPlay, onPlayFromHere: onPlayFromHere)
                    .onAppear {
                        if video.id == videos.last?.id {
                            onReachEnd?()
                        }
                    }
            }
        }
    }
}

/// "Continue Watching": started videos in a horizontal row; selecting one resumes it. Nothing while
/// there are none.
struct ContinueWatchingRow: View {
    let onOpenChannel: (ChannelRef) -> Void

    @Environment(WatchHistoryModel.self) private var watchHistory

    var body: some View {
        let videos = watchHistory.continueWatching
        if !videos.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                Text("Continue Watching")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 48) {
                        ForEach(videos) { video in
                            VideoGridCell(video: video, onOpenChannel: onOpenChannel, onRemove: {
                                watchHistory.removeFromContinueWatching(video.id)
                            })
                            .frame(width: 300)
                        }
                    }
                    .padding(.vertical, 24) // room for the focused card's lift and shadow
                }
                .scrollClipDisabled()
            }
            .focusSection()
        }
    }
}

/// The playback queue: Play and Clear, then its videos in order. Selecting one plays it, and the rest
/// follow; long press moves it to the front or removes it. Nothing while the queue is empty.
struct QueueRow: View {
    let onOpenChannel: (ChannelRef) -> Void

    @Environment(PlaybackController.self) private var playback
    @Environment(QueueModel.self) private var queue
    @State private var confirmsClear = false

    var body: some View {
        if !queue.videos.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                Text("Queue")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 40) {
                    Button("Play Queue", systemImage: "play.fill") { playback.playQueue() }
                    Button("Clear Queue", systemImage: "trash") { confirmsClear = true }
                }
                .focusSection()
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 48) {
                        ForEach(queue.videos) { video in
                            VideoGridCell(video: video, onOpenChannel: onOpenChannel)
                                .frame(width: 300)
                        }
                    }
                    .padding(.vertical, 24) // room for the focused card's lift and shadow
                }
                .scrollClipDisabled()
                .focusSection()
            }
            .confirmationDialog("Clear the queue?", isPresented: $confirmsClear, titleVisibility: .visible) {
                Button("Clear Queue", role: .destructive) { queue.clear() }
            }
        }
    }
}

/// One card; reads watch history here so a progress change only redraws this card.
private struct VideoGridCell: View {
    let video: VideoSummary
    let onOpenChannel: ((ChannelRef) -> Void)?
    var onPlay: (() -> Void)?
    var onRemove: (() -> Void)?
    var onPlayFromHere: ((VideoSummary) -> Void)?

    @Environment(PlaybackController.self) private var playback
    @Environment(WatchHistoryModel.self) private var watchHistory

    var body: some View {
        card.contextMenu {
            VideoMenu(
                video: video,
                onOpenChannel: onOpenChannel,
                onRemove: onRemove,
                onPlayFromHere: onPlayFromHere.map { play in { play(video) } },
            )
        } preview: {
            // An opaque preview of exactly the thumbnail; the default preview snapshots the
            // whole card (thumbnail and text) onto a platter.
            thumbnail
                .frame(width: VideoThumbnail.displaySize.width, height: VideoThumbnail.displaySize.height)
                .clipShape(VideoThumbnail.shape)
        }
    }

    /// The tvOS lockup: the borderless style lifts the thumbnail (highlight hover effect: lift,
    /// specular highlight, gimbal tilt) and moves the text below out of its way.
    private var card: some View {
        Button {
            playback.play(video)
            onPlay?()
        } label: {
            VideoCard(video: video, thumbnail: thumbnail)
        }
        .buttonStyle(.borderless)
        .buttonBorderShape(.roundedRectangle(radius: VideoThumbnail.cornerRadius))
        .accessibilityValue(watchHistory.progressDescription(for: video.id))
    }

    private var thumbnail: VideoThumbnail {
        VideoThumbnail(
            video: video,
            progress: watchHistory.progress(for: video.id),
            isWatched: watchHistory.isWatched(video.id),
        )
    }
}

/// Label of a borderless video button: the thumbnail carries the focus effect (badges and progress
/// move with it); title and details stay plain text.
struct VideoCard: View {
    let video: VideoSummary
    let thumbnail: VideoThumbnail

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            thumbnail
                .clipShape(VideoThumbnail.shape)
                .hoverEffect(.highlight)

            Text(video.title)
                .font(.callout)
                .foregroundStyle(.primary)
                .lineLimit(2, reservesSpace: true)
            // Date first: in narrow columns the end of the line is cut, and the feed is sorted by date.
            Text([video.published, video.channel?.name, video.viewCount].compactMap(\.self).joined(separator: " · "))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}
