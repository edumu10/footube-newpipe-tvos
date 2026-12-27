import FooTubeCore
import SwiftUI

/// Long-press menu of a subscribed channel, shared by both platforms.
struct ChannelMenu: View {
    let channel: ChannelRef
    let onOpen: (ChannelRef) -> Void

    var body: some View {
        Button("Open Channel", systemImage: "person.crop.rectangle") { onOpen(channel) }
        FavoriteButton(channelID: channel.id)
    }
}

struct FavoriteButton: View {
    let channelID: String

    @Environment(SubscriptionsModel.self) private var subscriptions

    var body: some View {
        if subscriptions.isFavorite(channelID) {
            Button("Remove from Favorites", systemImage: "star.slash") { subscriptions.toggleFavorite(channelID) }
        } else {
            Button("Add to Favorites", systemImage: "star") { subscriptions.toggleFavorite(channelID) }
        }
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

/// Header button of the Favorites filter: shows or hides its watched videos.
struct FavoritesWatchedButton: View {
    @AppStorage(DevicePreference.hideWatchedInFavorites) private var hideWatched = true

    var body: some View {
        Button(hideWatched ? LocalizedStringKey("Show Watched") : LocalizedStringKey("Hide Watched")) {
            hideWatched.toggle()
        }
    }
}
