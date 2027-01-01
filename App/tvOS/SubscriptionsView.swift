import FooTubeCore
import SwiftUI

/// Latest uploads from subscribed channels (stored on this device), with a sidebar of the channels
/// to filter the feed by one of them and open its full channel page. Watched videos are left out
/// unless Settings turns that off. The tab owner holds `path`.
struct SubscriptionsView: View {
    let catalog: any Catalog
    @Binding var path: NavigationPath
    /// Switches to the Search tab (sidebar and empty state).
    let onSearch: () -> Void

    @Environment(SubscriptionsModel.self) private var subscriptions
    @Environment(FeedModel.self) private var feed
    @Environment(WatchHistoryModel.self) private var watchHistory
    @AppStorage(DevicePreference.hideWatchedInSubscriptions) private var hideWatched = true
    @AppStorage(DevicePreference.hideWatchedInFavorites) private var hideWatchedInFavorites: Bool?
    @AppStorage(DevicePreference.minimumDuration) private var minimumDuration = MinimumDuration.off
    /// Sidebar selection. Can name a channel that is gone; `current` is the one in effect.
    @AppStorage(DevicePreference.subscriptionsFilter) private var filter = FeedFilter.all

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if subscriptions.subscriptions.isEmpty {
                    ContentUnavailableView {
                        Label("No Subscriptions", systemImage: "person.2")
                    } description: {
                        Text("Search for a channel, open it and choose Subscribe. New videos from your channels appear here.")
                    } actions: {
                        if let error = subscriptions.lastError {
                            ErrorMessage(message: error)
                        }
                        Button("Search YouTube", action: onSearch)
                    }
                } else {
                    HStack(alignment: .top, spacing: 0) {
                        ChannelSidebar(filter: $filter, onOpen: { path.append($0) }, onSearch: onSearch)
                            .frame(width: 460)
                        feedColumn
                            .id(current) // a new filter starts at the top
                    }
                }
            }
            .task(id: Set(subscriptions.subscriptions.map(\.id))) {
                await feed.refresh(subscriptions.subscriptions)
            }
            .onChange(of: current) { _, current in
                // Its channel or the last favorite was just removed: subscribing or marking one again
                // later must not bring the filter back. A saved filter that isn't valid yet at launch
                // is no change, so it is kept.
                if current == .all, filter != .all {
                    filter = .all
                }
            }
            .channelDestinations(catalog: catalog)
        }
    }

    /// The filter in effect: "All" after unsubscribing from the selected channel.
    private var current: FeedFilter {
        subscriptions.available(filter)
    }

    /// The selected channel; nil for the other filters.
    private var selected: Subscription? {
        guard case let .channel(id) = current else { return nil }
        return subscriptions.subscriptions.first { $0.id == id }
    }

    private var selectedGroup: ChannelGroup? {
        guard case let .group(id) = current else { return nil }
        return subscriptions.groups.first { $0.id == id }
    }

    /// The filter's videos, watched ones included.
    private var allVideos: [VideoSummary] {
        feed.snapshot?.videos(for: current, favorites: subscriptions.subscribedFavorites, groups: subscriptions.groups) ?? []
    }

    private var videos: [VideoSummary] {
        minimumDuration.videos(videosOfAnyLength, for: current)
    }

    private var videosOfAnyLength: [VideoSummary] {
        guard current.hidesWatched(general: hideWatched, inFavorites: hideWatchedInFavorites) else { return allVideos }
        return allVideos.filter { !watchHistory.isWatched($0.id) }
    }

    private var feedColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                if let error = subscriptions.lastError {
                    ErrorMessage(message: error)
                }
                header
                if current == .all {
                    ContinueWatchingRow(onOpenChannel: { path.append($0) })
                }
                if let error = feed.lastError {
                    ErrorMessage(message: error)
                }
                if videos.isEmpty, !videosOfAnyLength.isEmpty, !feed.isRefreshing {
                    Text("The recent videos here are shorter than the minimum length chosen in Settings.")
                        .foregroundStyle(.secondary)
                } else if let selected, videos.isEmpty, !feed.isRefreshing {
                    Text("No recent videos from \(selected.name) in the feed.")
                        .foregroundStyle(.secondary)
                } else if current == .favorites, videos.isEmpty, !feed.isRefreshing {
                    Group {
                        if allVideos.isEmpty {
                            Text("No recent videos from your favorites in the feed.")
                        } else {
                            Text("You've watched all recent videos from your favorites.")
                        }
                    }
                    .foregroundStyle(.secondary)
                } else if selectedGroup != nil, videos.isEmpty, !feed.isRefreshing {
                    Text("No recent videos from this group in the feed. Long-press a channel to add it to the group.")
                        .foregroundStyle(.secondary)
                }
                VideoGrid(videos: videos, onOpenChannel: { path.append($0) })
            }
            .padding(.vertical, 80)
            .padding(.horizontal, 60)
        }
        .scrollClipDisabled() // focused cards lift past the scroll view's edges
        .focusSection() // without cards, moving right from any sidebar row still reaches the header
    }

    private var header: some View {
        HStack(spacing: 32) {
            if let selected {
                Text(selected.name).font(.headline)
            } else if current == .favorites {
                Text("Favorites").font(.headline)
            } else if let selectedGroup {
                Text(selectedGroup.name).font(.headline)
            } else {
                Text("Latest").font(.headline)
            }
            if feed.isRefreshing {
                ProgressView()
            } else if let fetchedAt = feed.snapshot?.fetchedAt {
                Text("Updated \(fetchedAt, format: .relative(presentation: .named))")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let selected {
                Button("Open Channel") { path.append(selected.channel) }
            }
            if current == .favorites {
                FavoritesWatchedButton()
            }
            Button("Refresh") {
                Task { await feed.refresh(subscriptions.subscriptions, force: true) }
            }
            .disabled(feed.isRefreshing)
        }
    }
}

/// "Search" (also without going up to the tab bar), "All", "Favorites" (once there is one), the channel groups and one row per subscribed channel, favorites first.
/// Selecting the selected channel again opens its page (its row shows a chevron), so the page is
/// reachable without going up to the header; a long press on a channel offers that and the favorite
/// mark. Selecting (not just focusing) a row filters the feed, so moving left from the feed into the
/// sidebar never changes the filter by accident.
private struct ChannelSidebar: View {
    @Binding var filter: FeedFilter
    let onOpen: (ChannelRef) -> Void
    let onSearch: () -> Void

    @Environment(SubscriptionsModel.self) private var subscriptions
    @Environment(FeedModel.self) private var feed
    @Environment(WatchHistoryModel.self) private var watchHistory
    @FocusState private var focusedID: String?
    @State private var groupPrompt: GroupPrompt?

    var body: some View {
        let current = subscriptions.available(filter)
        let favorites = subscriptions.subscribedFavorites
        let withNew = feed.newVideos.channelIDs { watchHistory.isWatched($0) } // once for all channels
        // Favorites come first; without any there are no titles.
        let firstFavorite = favorites.isEmpty ? nil : subscriptions.subscriptions.first?.id
        let firstOther = favorites.isEmpty ? nil : subscriptions.subscriptions.first { !favorites.contains($0.id) }?.id
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                SidebarRow(title: String(localized: "Search"), isSelected: false, action: onSearch) {
                    Image(systemName: "magnifyingglass")
                        .font(.title3)
                        .frame(width: 64, height: 64)
                        .background(.gray.opacity(0.2), in: .circle)
                }
                SidebarRow(title: String(localized: "All"), isSelected: current == .all) {
                    filter = .all
                } icon: {
                    Image(systemName: "square.grid.2x2")
                        .font(.title3)
                        .frame(width: 64, height: 64)
                        .background(.gray.opacity(0.2), in: .circle)
                }
                if !favorites.isEmpty {
                    SidebarRow(title: String(localized: "Favorites"), isSelected: current == .favorites) {
                        filter = .favorites
                    } icon: {
                        Image(systemName: "star.fill")
                            .font(.title3)
                            .foregroundStyle(.yellow)
                            .frame(width: 64, height: 64)
                            .background(.gray.opacity(0.2), in: .circle)
                    }
                }
                ForEach(subscriptions.groups) { group in
                    groupItem(group, isSelected: current == .group(group.id))
                }
                ForEach(subscriptions.subscriptions) { subscription in
                    // The titles sit inside the rows' own stacks, in one list: a channel that changes
                    // section keeps its identity, and with it the focus.
                    VStack(alignment: .leading, spacing: 12) {
                        if subscription.id == firstFavorite {
                            SectionTitle(title: "Favorites")
                        } else if subscription.id == firstOther {
                            SectionTitle(title: "Other Channels")
                        }
                        row(subscription, isSelected: current == .channel(subscription.id), hasNew: withNew.contains(subscription.id))
                    }
                }
            }
            .padding(.vertical, 80)
            .padding(.leading, 60)
            .padding(.trailing, 20)
        }
        .scrollClipDisabled() // focused rows grow past the sidebar's edges
        // The tab bar stays while this list scrolls: cut the rows off at the safe area's top edge, below
        // the bar. The other edges stay open for focused rows and down to the screen's bottom.
        .mask {
            Rectangle()
                .padding(.horizontal, -60)
                .padding(.bottom, -200)
        }
        .focusSection()
        .groupPrompts($groupPrompt)
    }

    private func groupItem(_ group: ChannelGroup, isSelected: Bool) -> some View {
        SidebarRow(title: group.name, isSelected: isSelected) {
            filter = .group(group.id)
        } icon: {
            Image(systemName: "folder")
                .font(.title3)
                .frame(width: 64, height: 64)
                .background(.gray.opacity(0.2), in: .circle)
        }
        .contextMenu {
            GroupMenu(group: group, prompt: $groupPrompt)
        }
    }

    private func row(_ subscription: Subscription, isSelected: Bool, hasNew: Bool) -> some View {
        SidebarRow(
            title: subscription.name,
            isSelected: isSelected,
            isFavorite: subscriptions.isFavorite(subscription.id),
            hasNew: hasNew,
            opensWhenSelected: true,
        ) {
            if isSelected {
                onOpen(subscription.channel)
            } else {
                filter = .channel(subscription.id)
            }
        } icon: {
            RemoteImage(url: subscription.avatar, size: CGSize(width: 64, height: 64))
                .frame(width: 64, height: 64)
                .clipShape(.circle)
        }
        .focused($focusedID, equals: subscription.id)
        .contextMenu {
            ChannelMenu(
                channel: subscription.channel,
                onOpen: onOpen,
                onNewGroup: { groupPrompt = .create(channelID: subscription.id) },
                onMove: { keepFocus(on: subscription.id) },
            )
        }
    }

    /// The focus stays on a channel that changed places. Set again once the menu has closed, because
    /// closing it can leave the focus on the row that took the old place.
    private func keepFocus(on channelID: String) {
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            focusedID = channelID
        }
    }
}

/// Title above the favorites and above the other channels. Plain text, so it never takes focus.
private struct SectionTitle: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.top, 20)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct SidebarRow<Icon: View>: View {
    let title: String
    let isSelected: Bool
    var isFavorite = false
    var hasNew = false
    /// Selecting the row again opens a page: a chevron instead of the checkmark.
    var opensWhenSelected = false
    let action: () -> Void
    @ViewBuilder let icon: Icon

    var body: some View {
        Button(action: action) {
            HStack(spacing: 24) {
                icon
                Text(title)
                    .font(.callout)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if hasNew {
                    NewVideosBadge()
                        .font(.system(size: 14))
                }
                if isFavorite {
                    FavoriteBadge()
                        .font(.caption)
                }
                if isSelected {
                    Image(systemName: opensWhenSelected ? "chevron.right" : "checkmark")
                        .font(.callout)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityHint(isSelected && opensWhenSelected ? Text("Opens the channel") : Text(verbatim: ""))
    }
}
