import FooTubeCore
import Foundation
import Observation

/// Observable SponsorBlock skip settings: the Settings tab changes them, each new player session
/// reads them.
@MainActor
@Observable
final class SettingsModel {
    private(set) var skip: SkipSettings

    /// Called after this model changed the store (`SyncModel` schedules a round).
    @ObservationIgnored var onLocalChange: (@MainActor () -> Void)?

    private let store: SkipSettingsStore

    init(store: SkipSettingsStore) {
        self.store = store
        skip = store.load()
    }

    /// Reads the store again after sync merged another device's settings into it.
    func reload() {
        skip = store.load()
    }

    func setBehavior(_ behavior: SkipBehavior, for category: SponsorCategory) {
        skip.set(behavior, for: category)
        store.save(skip)
        onLocalChange?()
    }

    func restoreDefaults() {
        skip = .default
        store.save(skip)
        onLocalChange?()
    }
}

/// Display preferences of this device only (UserDefaults keys for `@AppStorage`; not synced).
enum DevicePreference {
    /// Subscriptions leave out videos with the Watched mark. Default on.
    static let hideWatchedInSubscriptions = "hideWatchedInSubscriptions"
    /// The Favorites filter leaves out videos with the Watched mark, whatever the setting above says.
    /// Default on; changed by a button in the filter's header.
    static let hideWatchedInFavorites = "hideWatchedInFavorites"
    /// The last filter chosen in Subscriptions (`FeedFilter`). Default all.
    static let subscriptionsFilter = "subscriptionsFilter"
    /// Channel pages leave out Shorts and live streams. Default on.
    static let fullVideosOnlyInChannel = "fullVideosOnlyInChannel"
    /// Language tag of the last subtitle track chosen in the player; absent means Off.
    static let subtitleLanguage = "subtitleLanguage"
}
