import CoreImage
import FooTubeCore
import SwiftUI
import UIKit

/// Settings tab laid out like the Apple TV's own Settings: a centred page title, the app's artwork
/// on the left with a short description of the focused row under it, grouped rows on the right.
/// SponsorBlock categories and the backup page open as pushed pages; the tab owner
/// holds `path` so returning from the tab bar goes back to the first page.
struct SettingsView: View {
    enum Destination: Hashable {
        case category(SponsorCategory)
        case backup
    }

    @Binding var path: [Destination]

    var body: some View {
        NavigationStack(path: $path) {
            SettingsPage()
                .navigationDestination(for: Destination.self) { destination in
                    switch destination {
                    case let .category(category):
                        SkipBehaviorPage(category: category)
                    case .backup:
                        BackupPage()
                    }
                }
        }
    }
}

private struct SettingsPage: View {
    enum Row: Hashable {
        case category(SponsorCategory)
        case restoreDefaults
        case hideWatched
        case minimumDuration
        case backup
        case syncState
        case syncNow
        case clearHistory
        case clearWatchLater
        case version
        case expiry
        case lastFailure
        case tabBarRecovery
        case credit(Credit)
    }

    private enum Confirmation: Identifiable {
        case history, watchLater
        var id: Self {
            self
        }
    }

    @Environment(SettingsModel.self) private var settings
    @Environment(WatchHistoryModel.self) private var watchHistory
    @Environment(WatchLaterModel.self) private var watchLater
    @Environment(SyncModel.self) private var sync
    @Environment(PlaybackController.self) private var playback
    @FocusState private var focus: Row?
    /// The description keeps the last row while focus is in the tab bar.
    @State private var described: Row = .category(.sponsor)
    @State private var confirmation: Confirmation?
    @State private var tabBarRecovery: TabBarRecovery?
    @AppStorage(DevicePreference.hideWatchedInSubscriptions) private var hideWatched = true
    @AppStorage(DevicePreference.hideWatchedInFavorites) private var hideWatchedInFavorites: Bool?
    @AppStorage(DevicePreference.minimumDuration) private var minimumDuration = MinimumDuration.off

    var body: some View {
        SettingsLayout(title: String(localized: "Settings"), description: description(of: described)) {
            Section("SponsorBlock") {
                ForEach(SponsorCategory.allCases, id: \.self) { category in
                    NavigationLink(value: SettingsView.Destination.category(category)) {
                        LabeledContent(category.localizedName, value: settings.skip.behavior(for: category).localizedName)
                    }
                    .focused($focus, equals: .category(category))
                }
                Button("Restore Defaults") { settings.restoreDefaults() }
                    .disabled(settings.skip.isDefault)
                    .focused($focus, equals: .restoreDefaults)
            }
            Section("Subscriptions") {
                Button {
                    hideWatched.toggle()
                    hideWatchedInFavorites = nil // Favorites too, until its own button is used again
                } label: {
                    LabeledContent("Hide Watched Videos") { Text(hideWatched ? "On" : "Off") }
                }
                .focused($focus, equals: .hideWatched)
                Button { minimumDuration = minimumDuration.next } label: {
                    LabeledContent("Hide Videos Shorter Than") {
                        if minimumDuration == .off {
                            Text("Off")
                        } else {
                            Text("\(minimumDuration.rawValue) min")
                        }
                    }
                }
                .focused($focus, equals: .minimumDuration)
            }
            Section("Backup") {
                NavigationLink(value: SettingsView.Destination.backup) {
                    Text("Save or Restore a Backup")
                }
                .focused($focus, equals: .backup)
            }
            Section("Sync") {
                Button {} label: { LabeledContent("Status") { SyncStateText(state: sync.state) } }
                    .focused($focus, equals: .syncState)
                if sync.isConfigured {
                    Button("Sync Now") { sync.syncNow() }
                        .focused($focus, equals: .syncNow)
                }
            }
            Section("History") {
                Button { confirmation = .history } label: {
                    LabeledContent("Clear Watch History") { Text("\(watchHistory.count) videos") }
                }
                .disabled(watchHistory.count == 0)
                .focused($focus, equals: .clearHistory)
                Button { confirmation = .watchLater } label: {
                    LabeledContent("Clear Watch Later") { Text("\(watchLater.items.count) videos") }
                }
                .disabled(watchLater.items.isEmpty)
                .focused($focus, equals: .clearWatchLater)
            }
            Section("About") {
                // Information rows are buttons without an action so they take focus and get a
                // description, like the Info rows of the Apple TV's own Settings.
                Button {} label: { LabeledContent("Version", value: AppInstall.version) }
                    .focused($focus, equals: .version)
                if let expiry = AppInstall.expiry {
                    Button {} label: {
                        LabeledContent("Expires") { Text(expiry, format: .relative(presentation: .named)) }
                    }
                    .focused($focus, equals: .expiry)
                }
                if let failure = playback.lastFailure {
                    Button {} label: {
                        LabeledContent("Last Playback Error") { Text(failure.date, format: .relative(presentation: .named)) }
                    }
                    .focused($focus, equals: .lastFailure)
                }
                if let tabBarRecovery {
                    Button {} label: {
                        LabeledContent("Tab Bar Brought Back") { Text(tabBarRecovery.date, format: .relative(presentation: .named)) }
                    }
                    .focused($focus, equals: .tabBarRecovery)
                }
                ForEach(Credit.allCases, id: \.self) { credit in
                    Button {} label: { LabeledContent(credit.name, value: credit.license) }
                        .focused($focus, equals: .credit(credit))
                }
            }
        }
        .onAppear { tabBarRecovery = LastTabBarRecovery().load() }
        .onChange(of: focus) { _, row in
            if let row {
                described = row
            }
        }
        .confirmationDialog(
            confirmation == .history ? "Clear watch history?" : "Clear Watch Later?",
            isPresented: Binding(get: { confirmation != nil }, set: {
                if !$0 {
                    confirmation = nil
                }
            }),
            titleVisibility: .visible,
            presenting: confirmation,
        ) { confirmed in
            switch confirmed {
            case .history:
                Button("Clear Watch History", role: .destructive) { watchHistory.clear() }
            case .watchLater:
                Button("Clear Watch Later", role: .destructive) { watchLater.clear() }
            }
        } message: { _ in
            Text("This can't be undone.")
        }
    }

    private func description(of row: Row) -> SettingsDescription {
        switch row {
        case let .category(category):
            SettingsDescription(text: category.localizedDescription)
        case .restoreDefaults:
            SettingsDescription(text: String(localized: "By default, sponsor segments are skipped automatically and every other category shows a Skip button."))
        case .hideWatched:
            SettingsDescription(text: String(localized: "Videos you watched to the end don't appear in Subscriptions. This setting is for this Apple TV only."))
        case .minimumDuration:
            SettingsDescription(text: String(localized: "Leaves shorter videos out of All, Favorites and your groups. A channel you choose by itself still shows everything, and live streams and premieres always appear. This setting is for this Apple TV only."))
        case .backup:
            SettingsDescription(text: String(localized: "Save your channels, favorites, groups, Watch Later, queue, history and settings to your phone or computer, or restore them from there. Also imports NewPipe's subscriptions.json."))
        case .syncState:
            if let host = sync.serverHost {
                SettingsDescription(
                    text: String(localized: "Subscriptions, Watch Later, History and SponsorBlock settings sync with your household's own server, \(host). Nothing goes anywhere else."),
                    detail: sync.state.explanation,
                )
            } else {
                SettingsDescription(text: String(localized: "Sync is off: subscriptions, Watch Later, History and SponsorBlock settings stay on this Apple TV. To share them between the household's Apple TVs, run your own sync server and pass its URL and token to scripts/run-device.sh (see the README)."))
            }
        case .syncNow:
            SettingsDescription(text: String(localized: "Syncs right away. FooTube also syncs when it opens, every 5 minutes while it's open, and a few seconds after each change."))
        case .clearHistory:
            SettingsDescription(
                text: String(localized: "Clearing removes every video from History, with its resume position and watched mark. Subscriptions and Watch Later stay."),
                detail: sync.isConfigured ? String(localized: "Sync is on: History is cleared on every Apple TV of the household.") : nil,
            )
        case .clearWatchLater:
            SettingsDescription(
                text: String(localized: "Clearing removes every saved video from Watch Later. History and subscriptions stay."),
                detail: sync.isConfigured ? String(localized: "Sync is on: Watch Later is cleared on every Apple TV of the household.") : nil,
            )
        case .version:
            SettingsDescription(
                text: String(localized: "Plays YouTube without ads: streams are found on this Apple TV and play in Apple's player. Not affiliated with YouTube or Google; using YouTube this way is against its Terms of Service."),
                detail: sync.isConfigured
                    ? String(localized: "Subscriptions, History, Watch Later and settings are kept on this Apple TV and on your household's own sync server. No account, no other server.")
                    : String(localized: "Subscriptions, History, Watch Later and settings stay on this Apple TV. No account, no server."),
            )
        case .expiry:
            SettingsDescription(text: AppInstall.expiry.map { String(localized: "This install stops launching on \($0.formatted(date: .long, time: .shortened)). Run scripts/run-device.sh again to renew it; subscriptions, history and Watch Later stay.") } ?? "")
        case .lastFailure:
            SettingsDescription(
                text: String(localized: "The last video that couldn't be loaded, for reporting the problem."),
                detail: playback.lastFailure.map { "\($0.videoID) · \($0.date.formatted(date: .numeric, time: .shortened))\n\($0.detail)" },
            )
        case .tabBarRecovery:
            SettingsDescription(
                text: String(localized: "The bar at the top had disappeared and FooTube brought it back. A photo of this helps to find out why."),
                detail: tabBarRecovery?.explanation,
            )
        case let .credit(credit):
            SettingsDescription(text: credit.text)
        }
    }
}

private extension TabBarRecovery {
    /// When, what was wrong and what came before, a line each.
    var explanation: String {
        var lines = [
            "\(date.formatted(date: .numeric, time: .shortened)) · \(String(localized: "Times: \(count)"))",
            problems.map(\.localizedName).joined(separator: ", "),
        ]
        if let sincePlayer {
            lines.append(String(localized: "\(sincePlayer) s after closing a video"))
        }
        if let sinceActive {
            lines.append(String(localized: "\(sinceActive) s after opening the app"))
        }
        return lines.joined(separator: "\n")
    }
}

private extension TabBarRecovery.Problem {
    var localizedName: String {
        switch self {
        case .hidden: String(localized: "hidden by tvOS")
        case .viewHidden: String(localized: "view hidden")
        case let .transparent(percent): String(localized: "opacity \(percent)/100")
        case let .offScreen(y): String(localized: "off screen (\(y))")
        }
    }
}

/// Saves and restores backups (`AppBackup`, or NewPipe's `subscriptions.json`) over a temporary local
/// HTTP server. tvOS has no document picker, so the QR code or URL is opened from a phone or computer on
/// the same Wi-Fi.
private struct BackupPage: View {
    @Environment(SubscriptionsModel.self) private var subscriptions
    @Environment(FavoriteVideosModel.self) private var favoriteVideos
    @Environment(WatchLaterModel.self) private var watchLater
    @Environment(QueueModel.self) private var queue
    @Environment(WatchHistoryModel.self) private var watchHistory
    @Environment(SettingsModel.self) private var settings
    @State private var server: SubscriptionBackupServer?
    @State private var message: String?
    @State private var errorMessage: String?

    var body: some View {
        SettingsLayout(
            title: String(localized: "Backup"),
            description: SettingsDescription(
                text: String(localized: "Scan the code with your phone, or open the address on a computer connected to the same Wi-Fi."),
                detail: message,
            ),
        ) {
            Section {
                if let url = server?.urls.first {
                    QRCodeView(text: url.absoluteString)
                        .frame(width: 420, height: 420)
                        .frame(maxWidth: .infinity)
                    Text(url.absoluteString)
                        .font(.footnote)
                } else if let errorMessage {
                    ErrorMessage(message: errorMessage)
                } else if server?.port != nil {
                    ErrorMessage(message: String(localized: "This Apple TV has no address on your home network. Connect it to Wi-Fi or Ethernet and open this page again."))
                } else {
                    ProgressView()
                }
                if let message {
                    Text(message)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("On the page that opens you can download a backup or restore one. Restoring deletes nothing: it adds what is missing here and replaces only the settings.")
                    Text("The server stops when you leave this page or after 10 minutes. Only devices on your Wi-Fi can reach it.")
                }
            }
        }
        .task {
            let server = subscriptions.backupServer
            server.onImport = { result in
                reloadModels()
                message = Self.message(for: result)
            }
            do {
                try server.start()
                self.server = server
            } catch {
                errorMessage = String(localized: "Couldn't start the local transfer server: \(error.localizedDescription)")
            }
        }
        .task(id: server?.urls.first) {
            guard server?.urls.first != nil else { return }
            do {
                try await Task.sleep(for: .seconds(600))
            } catch {
                return
            }
            server?.stop()
            server = nil
            message = String(localized: "Transfer timed out. Go back and open this page again.")
        }
        .onDisappear {
            server?.stop()
            server = nil
        }
    }

    /// Shows what the server wrote to the stores.
    private func reloadModels() {
        subscriptions.reloadAndNotifyChange()
        favoriteVideos.reload()
        watchLater.reloadAndNotifyChange()
        queue.reload()
        watchHistory.reloadAndNotifyChange()
        settings.reloadAndNotifyChange()
    }

    private static func message(for result: AppBackup.Result) -> String {
        guard let videos = result.videos else {
            return String(localized: "Imported \(result.channels.count) subscriptions (\(result.skipped) skipped).")
        }
        let restored = String(localized: "Backup restored. Channels: \(result.channels.count). Videos added: \(videos).")
        guard result.leftOut > 0 else { return restored }
        return restored + " " + String(localized: "Videos left out because their list is full: \(result.leftOut).")
    }
}

/// QR rendering of the local transfer URL using Core Image's built-in generator.
private struct QRCodeView: View {
    let text: String

    private static let context = CIContext()

    var body: some View {
        Group {
            if let image = makeImage() {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "qrcode")
            }
        }
    }

    private func makeImage() -> UIImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = Self.context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

/// The three behaviors of one SponsorBlock category, titled with the category; the description
/// explains the category and the focused behavior.
private struct SkipBehaviorPage: View {
    let category: SponsorCategory

    @Environment(SettingsModel.self) private var settings
    @FocusState private var focus: SkipBehavior?
    @State private var described: SkipBehavior?

    var body: some View {
        let current = settings.skip.behavior(for: category)
        SettingsLayout(
            title: category.localizedName,
            description: SettingsDescription(text: category.localizedDescription, detail: (described ?? current).explanation),
        ) {
            Section {
                ForEach(SkipBehavior.allCases, id: \.self) { behavior in
                    Button {
                        settings.setBehavior(behavior, for: category)
                    } label: {
                        HStack {
                            Text(behavior.localizedName)
                            Spacer()
                            if behavior == current {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                    .focused($focus, equals: behavior)
                }
            }
        }
        .defaultFocus($focus, current)
        .onChange(of: focus) { _, behavior in
            if let behavior {
                described = behavior
            }
        }
    }
}

private extension SyncModel.State {
    /// Second paragraph of the Status description: what to do about a problem.
    var explanation: String? {
        switch self {
        case .off, .syncing, .synced: nil
        case .offline: String(localized: "The sync server can't be reached. Changes stay on this Apple TV and sync once it's back.")
        case .failed: String(localized: "The sync server answered with an error. FooTube tries again at the next sync; the server's log (wrangler tail) has the details.")
        case .tokenRejected: String(localized: "The sync server rejected this Apple TV's token. Run scripts/run-device.sh again with the server's current token.")
        case .updateRequired: String(localized: "Another Apple TV saved data in a newer format. Install the current FooTube here; until then that data doesn't sync.")
        }
    }
}

/// What the left column says about the focused row.
private struct SettingsDescription: Hashable {
    let text: String
    /// Second paragraph, e.g. what the focused option does.
    var detail: String?
}

/// Artwork and description left, grouped rows right, page title centred above.
private struct SettingsLayout<Rows: View>: View {
    let title: String
    let description: SettingsDescription
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(spacing: 40) {
            // Part of the page rather than `navigationTitle`, which floats over the list as it scrolls.
            Text(title)
                .font(.title3.bold())
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: 100) {
                VStack(spacing: 48) {
                    Image("AppArtwork")
                        .resizable()
                        .aspectRatio(5 / 3, contentMode: .fit)
                        .frame(width: 520)
                        .clipShape(.rect(cornerRadius: 28))
                        .accessibilityHidden(true)
                    // Fixed height, so the artwork stays put while the text changes.
                    ZStack(alignment: .top) {
                        DescriptionText(description: description)
                            .id(description)
                            .transition(.opacity)
                    }
                    .frame(height: 300, alignment: .top)
                    .animation(.easeOut(duration: 0.2), value: description)
                }
                .frame(width: 620)
                .frame(maxHeight: .infinity)
                List {
                    rows
                }
                .listStyle(.grouped)
            }
        }
        .padding(.horizontal, 80)
    }
}

private struct DescriptionText: View {
    let description: SettingsDescription

    var body: some View {
        VStack(spacing: 20) {
            Text(description.text)
                .foregroundStyle(.secondary)
            if let detail = description.detail {
                Text(detail)
            }
        }
        .font(.callout)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}
