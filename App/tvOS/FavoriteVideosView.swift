import FooTubeCore
import SwiftUI

/// Videos marked with "Add to Favorite Videos" (long press on a video, or the heart in the player),
/// most recently marked first. Channels open in this tab's navigation stack, whose `path` the tab
/// owner holds.
struct FavoriteVideosView: View {
    let catalog: any Catalog
    @Binding var path: [ChannelRef]

    @Environment(FavoriteVideosModel.self) private var favoriteVideos

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if favoriteVideos.videos.isEmpty {
                    ContentUnavailableView(
                        "No Favorite Videos",
                        systemImage: "heart",
                        description: Text("Press and hold a video and choose Add to Favorite Videos, or use the heart in the player."),
                    )
                } else {
                    ScrollView {
                        VideoGrid(videos: favoriteVideos.videos, onOpenChannel: { path.append($0) })
                            .padding(80)
                    }
                    .scrollClipDisabled() // focused lockups lift past the scroll view's edges
                }
            }
            .navigationDestination(for: ChannelRef.self) { channel in
                ChannelView(catalog: catalog, channel: channel)
            }
        }
    }
}

/// Adds the video to the favorite videos or removes it, in a video's long-press menu. A failure shows
/// in the status banner.
struct FavoriteVideoButton: View {
    let video: VideoSummary

    @Environment(FavoriteVideosModel.self) private var favoriteVideos
    @Environment(PlaybackController.self) private var playback

    var body: some View {
        // A heart: the star marks favorite channels.
        if favoriteVideos.contains(video.id) {
            Button("Remove from Favorite Videos", systemImage: "heart.slash", action: toggle)
        } else {
            Button("Add to Favorite Videos", systemImage: "heart", action: toggle)
        }
    }

    private func toggle() {
        if let message = favoriteVideos.toggle(video) {
            playback.fail(message)
        }
    }
}
