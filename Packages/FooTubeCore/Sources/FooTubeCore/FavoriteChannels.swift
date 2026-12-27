import Foundation

/// Subscribed channels marked as favorites, listed before the others. Kept on this device only: the
/// synced subscriptions document has no field for it, and devices with an older version would drop one.
public struct FavoriteChannels {
    private let defaults: UserDefaults
    /// Channel IDs in the order the user gave them.
    private let key = "favoriteChannels.v2"
    /// Channel IDs without an order of their own.
    private let legacyKey = "favoriteChannels.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func ids() -> Set<String> {
        Set(ordered())
    }

    /// First to last.
    public func ordered() -> [String] {
        defaults.stringArray(forKey: key) ?? defaults.stringArray(forKey: legacyKey) ?? []
    }

    /// Takes favorites over from the version without an order, in the order they were listed then: that
    /// of `subscriptions`. Does nothing once done.
    public func migrate(_ subscriptions: [Subscription]) {
        guard defaults.stringArray(forKey: key) == nil, let legacy = defaults.stringArray(forKey: legacyKey) else { return }
        let listed = Self.favoritesFirst(subscriptions, favorites: Set(legacy)).map(\.id).filter(legacy.contains)
        defaults.set(listed + legacy.filter { !listed.contains($0) }, forKey: key)
        defaults.removeObject(forKey: legacyKey)
    }

    /// A new favorite goes last.
    public func set(_ isFavorite: Bool, for channelID: String) {
        var ids = ordered()
        if !isFavorite {
            ids.removeAll { $0 == channelID }
        } else if !ids.contains(channelID) {
            ids.append(channelID)
        }
        defaults.set(ids, forKey: key)
    }

    /// Swaps a favorite with the one before (-1) or after it (1), see `moved`.
    public func move(_ channelID: String, by offset: Int, visible: Set<String>) {
        guard let order = Self.moved(channelID, by: offset, in: ordered(), visible: visible) else { return }
        defaults.set(order, forKey: key)
    }

    /// `order` with the favorite swapped with its neighbor among the `visible` ones (subscribed
    /// channels), or nil at the end of the list.
    public static func moved(_ channelID: String, by offset: Int, in order: [String], visible: Set<String>) -> [String]? {
        let shown = order.indices.filter { visible.contains(order[$0]) }
        guard let position = shown.firstIndex(where: { order[$0] == channelID }), shown.indices.contains(position + offset) else { return nil }
        var order = order
        order.swapAt(shown[position], shown[position + offset])
        return order
    }

    /// Favorites first, in their own order; the others keep the order of `subscriptions`.
    public static func favoritesFirst(_ subscriptions: [Subscription], order: [String]) -> [Subscription] {
        let favorites = order.compactMap { id in subscriptions.first { $0.id == id } }
        return favorites + subscriptions.filter { !order.contains($0.id) }
    }

    /// Favorites first; both groups keep the order of `subscriptions`.
    public static func favoritesFirst(_ subscriptions: [Subscription], favorites: Set<String>) -> [Subscription] {
        subscriptions.filter { favorites.contains($0.id) } + subscriptions.filter { !favorites.contains($0.id) }
    }
}
