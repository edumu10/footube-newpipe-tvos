import Foundation

/// Subscribed channels marked as favorites, listed before the others. Kept on this device only: the
/// synced subscriptions document has no field for it, and devices with an older version would drop one.
public struct FavoriteChannels {
    private let defaults: UserDefaults
    private let key = "favoriteChannels.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func ids() -> Set<String> {
        Set(defaults.stringArray(forKey: key) ?? [])
    }

    public func set(_ isFavorite: Bool, for channelID: String) {
        var ids = ids()
        if isFavorite {
            ids.insert(channelID)
        } else {
            ids.remove(channelID)
        }
        defaults.set(ids.sorted(), forKey: key)
    }

    /// Favorites first; both groups keep the order of `subscriptions`.
    public static func favoritesFirst(_ subscriptions: [Subscription], favorites: Set<String>) -> [Subscription] {
        subscriptions.filter { favorites.contains($0.id) } + subscriptions.filter { !favorites.contains($0.id) }
    }
}
