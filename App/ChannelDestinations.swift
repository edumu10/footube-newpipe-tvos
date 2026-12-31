import FooTubeCore
import SwiftUI

/// Link value: a channel's playlists page.
struct ChannelPlaylists: Hashable {
    let channel: ChannelRef
    let start: PlaylistsCursor
}

extension View {
    /// The pages every tab's navigation stack can open: a channel, its playlists and one playlist.
    func channelDestinations(catalog: any Catalog) -> some View {
        navigationDestination(for: ChannelRef.self) { channel in
            ChannelView(catalog: catalog, channel: channel)
        }
        .navigationDestination(for: ChannelPlaylists.self) { playlists in
            PlaylistsView(catalog: catalog, playlists: playlists)
        }
        .navigationDestination(for: PlaylistSummary.self) { playlist in
            PlaylistView(catalog: catalog, playlist: playlist)
        }
    }
}
