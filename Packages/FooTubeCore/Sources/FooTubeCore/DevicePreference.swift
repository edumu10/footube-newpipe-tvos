import Foundation

/// Display preferences of this device only (`UserDefaults` keys for `@AppStorage`; not synced).
public enum DevicePreference {
    /// Subscriptions leave out videos with the Watched mark. Default on.
    public static let hideWatchedInSubscriptions = "hideWatchedInSubscriptions"
    /// The Favorites filter's own choice, made with the button in its header. Absent means the setting
    /// above, and changing that setting removes it: the last change wins.
    public static let hideWatchedInFavorites = "hideWatchedInFavorites"
    /// Subscriptions leave out shorter videos (`MinimumDuration`). Default off.
    public static let minimumDuration = "minimumDuration"
    /// The last filter chosen in Subscriptions (`FeedFilter`). Default all.
    public static let subscriptionsFilter = "subscriptionsFilter"
    /// Channel pages leave out Shorts and live streams. Default on.
    public static let fullVideosOnlyInChannel = "fullVideosOnlyInChannel"
    /// Language tag of the last subtitle track chosen in the player; absent means Off.
    public static let subtitleLanguage = "subtitleLanguage"

    /// The preferences a backup keeps; nil is the default. The last filter isn't one: it's just where
    /// the user was.
    struct Values: Codable {
        let hideWatchedInSubscriptions: Bool?
        let hideWatchedInFavorites: Bool?
        let minimumDuration: Int?
        let fullVideosOnlyInChannel: Bool?
        let subtitleLanguage: String?
    }

    static func values(in defaults: UserDefaults) -> Values {
        Values(
            hideWatchedInSubscriptions: defaults.object(forKey: hideWatchedInSubscriptions) as? Bool,
            hideWatchedInFavorites: defaults.object(forKey: hideWatchedInFavorites) as? Bool,
            minimumDuration: defaults.object(forKey: minimumDuration) as? Int,
            fullVideosOnlyInChannel: defaults.object(forKey: fullVideosOnlyInChannel) as? Bool,
            subtitleLanguage: defaults.string(forKey: subtitleLanguage),
        )
    }

    static func set(_ values: Values, in defaults: UserDefaults) {
        defaults.set(values.hideWatchedInSubscriptions, forKey: hideWatchedInSubscriptions)
        defaults.set(values.hideWatchedInFavorites, forKey: hideWatchedInFavorites)
        defaults.set(values.minimumDuration, forKey: minimumDuration)
        defaults.set(values.fullVideosOnlyInChannel, forKey: fullVideosOnlyInChannel)
        defaults.set(values.subtitleLanguage, forKey: subtitleLanguage)
    }
}
