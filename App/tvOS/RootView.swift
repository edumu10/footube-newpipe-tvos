import FooTubeCore
import SwiftUI

/// Tabs plus the shared full-screen player and resolve/failure banner.
struct RootView: View {
    enum TabID: Hashable {
        case subscriptions, search, watchLater, favoriteVideos, history, settings
    }

    let catalog: any Catalog
    @State var playback: PlaybackController
    @State var subscriptions: SubscriptionsModel
    @State var feed: FeedModel
    @State private var favoriteVideos = FavoriteVideosModel()
    @State private var didAutoplay = false
    /// The player's cover is on screen, or still closing: an alert has to wait until it's gone.
    @State private var playerIsOpen = false
    @State private var selectedTab: TabID = .subscriptions
    /// Navigation path (pushed channel and playlist pages) of each tab.
    @State private var paths: [TabID: NavigationPath] = [:]
    /// Navigation path of the Settings tab (an open SponsorBlock category or the backup page).
    @State private var settingsPath: [SettingsView.Destination] = []
    /// The user moved focus to the tab bar (not tvOS parking it there, see `focusMoved`).
    @State private var userIsInTabBar = false
    @State private var tabBar = TabBarRestorer()
    /// Tabs whose content had focus before; the first visit (launch, tab switch) is not a "return".
    @State private var visitedTabs: Set<TabID> = []

    var body: some View {
        TabView(selection: $selectedTab) {
            // Six tabs with icon and name don't fit the tab bar in Spanish: names only, and icons only
            // for the two everyone knows, like Apple's TV app.
            Tab(value: .subscriptions) {
                SubscriptionsView(catalog: catalog, path: path(.subscriptions), onSearch: { selectedTab = .search })
            } label: {
                Text("Subscriptions")
            }
            Tab(value: .search, role: .search) {
                SearchView(catalog: catalog, path: path(.search))
            } label: {
                Image(systemName: "magnifyingglass").accessibilityLabel(Text("Search"))
            }
            Tab(value: .watchLater) {
                WatchLaterView(catalog: catalog, path: path(.watchLater))
            } label: {
                Text("Watch Later")
            }
            Tab(value: .favoriteVideos) {
                FavoriteVideosView(catalog: catalog, path: path(.favoriteVideos))
            } label: {
                Text("Favorite Videos")
            }
            Tab(value: .history) {
                HistoryView(catalog: catalog, path: path(.history))
            } label: {
                Text("History")
            }
            Tab(value: .settings) {
                SettingsView(path: $settingsPath)
            } label: {
                Image(systemName: "gear").accessibilityLabel(Text("Settings"))
            }
        }
        .toolbar(.visible, for: .tabBar)
        .environment(playback)
        .environment(subscriptions)
        .environment(feed)
        .environment(favoriteVideos)
        .onReceive(NotificationCenter.default.publisher(for: UIFocusSystem.didUpdateNotification)) { note in
            focusMoved(note)
            if isAtSubscriptions, !playerIsOpen {
                tabBar.restoreIfNeeded(evenOffScreen: true)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            tabBar.becameActive = .now
        }
        .overlay(alignment: .bottom) {
            StatusBanner(status: playback.status)
        }
        // Presented while there is a session; Up next and the queue swap the session inside the same cover (a new
        // PlayerView per video via `.id`) instead of dismissing and presenting again.
        .fullScreenCover(isPresented: Binding(get: { playback.session != nil }, set: {
            if !$0 {
                playback.close()
            }
        }), onDismiss: playerClosed) {
            if let session = playback.session {
                PlayerView(session: session, playback: playback, favoriteVideos: favoriteVideos)
                    .id(session.id)
                    .onAppear { playerIsOpen = true }
                    .ignoresSafeArea()
                    // Top left: the transport bar, often shown right after a skip, covers the bottom.
                    .overlay(alignment: .topLeading) {
                        if let notice = session.notice {
                            Text(notice)
                                .font(.callout)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 12)
                                .background(.black.opacity(0.7), in: .capsule)
                                .padding(60)
                                .transition(.opacity)
                                .allowsHitTesting(false)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        StatusBanner(status: playback.status) // loading the next video
                    }
                    .animation(.easeOut(duration: 0.3), value: session.notice)
                    // Always over video: overlays stay light-on-dark whatever the system appearance.
                    .environment(\.colorScheme, .dark)
                    .onExitCommand { playback.close() }
            }
        }
        .alert(
            "Couldn't Load This Video",
            isPresented: Binding(get: { playback.failure != nil && !playerIsOpen }, set: {
                if !$0 {
                    playback.dismissFailure()
                }
            }),
            presenting: playback.failure,
        ) { failure in
            Button("Try Again") { playback.retry(failure) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("YouTube didn't answer as expected. Check your internet connection or try again in a few minutes. The technical detail is in Settings, under Last Playback Error.")
        }
        .task {
            // Debug/test hooks (simctl/devicectl launch arguments), once per launch:
            // `-play <id or URL>`, `-subscribe <channelID>` (comma-separated for several).
            guard !didAutoplay else { return }
            didAutoplay = true
            let defaults = UserDefaults.standard
            if defaults.string(forKey: "search") != nil || defaults.string(forKey: "channel") != nil {
                selectedTab = .search
            }
            for id in defaults.string(forKey: "subscribe")?.split(separator: ",") ?? [] where !subscriptions.isSubscribed(String(id)) {
                if let page = try? await catalog.channel(String(id)) {
                    subscriptions.toggle(page.channel, avatar: page.avatar)
                }
            }
            if let value = defaults.string(forKey: "play"), let id = VideoID(parsing: value) {
                playback.play(id)
            }
        }
    }

    /// The subscriptions themselves, not a page opened from them. The tab bar stays there while the lists scroll.
    private var isAtSubscriptions: Bool {
        selectedTab == .subscriptions && paths[.subscriptions]?.isEmpty ?? true
    }

    private func playerClosed() {
        playerIsOpen = false
        tabBar.playerClosed = .now
        restoreTabBar()
    }

    /// tvOS sometimes leaves the tab bar hidden, or focus unrestored, after the player's
    /// full-screen cover dismisses: moving up then never brings the menu (or Search) back.
    /// Once dismissal settles, the bar is brought back and, only if nothing has focus, gets it.
    /// On the subscriptions screen, later focus moves check the bar again.
    private func restoreTabBar() {
        userIsInTabBar = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            tabBar.restoreIfNeeded(evenOffScreen: isAtSubscriptions)
            tabBar.focusIfNothingIs()
        }
    }

    /// Returning from the tab bar into a tab = "choose it again": the tab goes back to its root
    /// (Apple's tab bar convention). Search keeps its query and results, so overshooting from the
    /// search keyboard to the tab bar loses nothing. tvOS calls no selection binding when the current
    /// tab is chosen again, so the focus system is observed instead.
    private func focusMoved(_ note: Notification) {
        // Updates without a focused item (launch, scene changes) are neither tab bar nor content.
        // SwiftUI buttons are focus items but not UIViews; only the tab bar is UIKit.
        guard let context = note.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext,
              let item = context.nextFocusedItem else { return }
        if (item as? UIView).map(Self.isInTabBar) ?? false {
            // tvOS parks focus on the tab bar (no previous item) while a pushed page has nothing
            // focusable yet; moving on into that page is not a return from the tab bar.
            userIsInTabBar = userIsInTabBar || context.previouslyFocusedItem != nil
            return
        }
        if userIsInTabBar, visitedTabs.contains(selectedTab) {
            paths[selectedTab] = NavigationPath()
            if selectedTab == .settings {
                settingsPath = []
            }
        }
        userIsInTabBar = false
        visitedTabs.insert(selectedTab)
    }

    private func path(_ tab: TabID) -> Binding<NavigationPath> {
        Binding(get: { paths[tab] ?? NavigationPath() }, set: { paths[tab] = $0 })
    }

    private static func isInTabBar(_ view: UIView) -> Bool {
        sequence(first: view, next: \.superview).contains { $0 is UITabBar }
    }
}

private struct StatusBanner: View {
    let status: PlaybackController.Status

    var body: some View {
        Group {
            switch status {
            case .idle:
                EmptyView()
            case let .resolving(title):
                HStack(spacing: 24) {
                    ProgressView()
                    if let title {
                        Text("Loading “\(title)”…")
                    } else {
                        Text("Loading video…")
                    }
                }
                .lineLimit(1)
                .padding(24)
                .background(.regularMaterial, in: .capsule)
            case let .failed(message):
                ErrorMessage(message: message)
                    .padding(24)
                    .background(.regularMaterial, in: .rect(cornerRadius: 20))
            }
        }
        .padding(.horizontal, 160)
        .padding(.bottom, 40)
        .allowsHitTesting(false)
    }
}
