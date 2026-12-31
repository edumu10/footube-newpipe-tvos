import FooTubeCore
import SwiftUI

/// Long-press menu of a subscribed channel, shared by both platforms.
struct ChannelMenu: View {
    let channel: ChannelRef
    let onOpen: (ChannelRef) -> Void
    /// Asks for the name of a new group with this channel.
    let onNewGroup: () -> Void
    /// Called after the channel changed its place in the list.
    var onMove: () -> Void = {}

    @Environment(SubscriptionsModel.self) private var subscriptions

    var body: some View {
        Button("Open Channel", systemImage: "person.crop.rectangle") { onOpen(channel) }
        // Channels are a column on Apple TV and a row on iPhone and iPad.
        #if os(tvOS)
            moveButton("Move Up", systemImage: "arrow.up", by: -1)
            moveButton("Move Down", systemImage: "arrow.down", by: 1)
        #else
            moveButton("Move Left", systemImage: "arrow.left", by: -1)
            moveButton("Move Right", systemImage: "arrow.right", by: 1)
        #endif
        FavoriteButton(channelID: channel.id, onChange: onMove)
        ChannelGroupMenu(channelID: channel.id, onNewGroup: onNewGroup)
    }

    /// Only for favorites that can move that way.
    @ViewBuilder
    private func moveButton(_ title: LocalizedStringKey, systemImage: String, by offset: Int) -> some View {
        if subscriptions.canMoveFavorite(channel.id, by: offset) {
            Button(title, systemImage: systemImage) {
                subscriptions.moveFavorite(channel.id, by: offset)
                onMove()
            }
        }
    }
}

struct FavoriteButton: View {
    let channelID: String
    var onChange: () -> Void = {}

    @Environment(SubscriptionsModel.self) private var subscriptions

    var body: some View {
        if subscriptions.isFavorite(channelID) {
            Button("Remove from Favorites", systemImage: "star.slash", action: toggle)
        } else {
            Button("Add to Favorites", systemImage: "star", action: toggle)
        }
    }

    private func toggle() {
        subscriptions.toggleFavorite(channelID)
        onChange()
    }
}

/// Marks a favorite in the channel lists.
struct FavoriteBadge: View {
    var body: some View {
        Image(systemName: "star.fill")
            .foregroundStyle(.yellow)
            .accessibilityLabel(Text("Favorite"))
    }
}

/// Marks a channel with recent videos that aren't watched yet.
struct NewVideosBadge: View {
    var body: some View {
        Image(systemName: "circle.fill")
            .foregroundStyle(.blue)
            .accessibilityLabel(Text("New videos"))
    }
}

/// Header button of the Favorites filter: shows or hides its watched videos. Follows the setting for
/// all subscriptions until it's used.
struct FavoritesWatchedButton: View {
    @AppStorage(DevicePreference.hideWatchedInSubscriptions) private var general = true
    @AppStorage(DevicePreference.hideWatchedInFavorites) private var inFavorites: Bool?

    var body: some View {
        let hideWatched = FeedFilter.favorites.hidesWatched(general: general, inFavorites: inFavorites)
        Button(hideWatched ? LocalizedStringKey("Show Watched") : LocalizedStringKey("Hide Watched")) {
            inFavorites = !hideWatched
        }
    }
}
