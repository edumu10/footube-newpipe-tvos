import Foundation

/// The user's order of the favorite channels, listed before the others. Kept on this device only; which
/// channels are favorites is part of the subscriptions (`SubscriptionStore.favorites`) and synced.
public struct FavoriteChannels {
    private let defaults: UserDefaults
    /// Channel IDs in the order the user gave them.
    private let key = "favoriteChannels.v2"
    /// Channel IDs without an order of their own.
    private let legacyKey = "favoriteChannels.v1"
    /// Set once the favorites kept here, before they were synced, moved to the subscriptions.
    private let adoptedKey = "favoriteChannels.adopted"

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

    /// Marks the favorites kept only here in `store`, once. Later this list is just an order.
    public func moveMarks(to store: SubscriptionStore) throws {
        guard !defaults.bool(forKey: adoptedKey) else { return }
        try store.adoptFavorites(ordered())
        defaults.set(true, forKey: adoptedKey)
    }

    /// The order after a change to the favorites, here or on another device: channels that aren't one
    /// any more leave, new ones go last, in the order of `channels`.
    public func update(favorites: Set<String>, channels: [String]) -> [String] {
        for id in ordered() where !favorites.contains(id) {
            set(false, for: id)
        }
        let known = ids()
        for id in channels where favorites.contains(id) && !known.contains(id) {
            set(true, for: id)
        }
        return ordered()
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

    /// For `AppBackup`: the backup's order, then the favorites it doesn't have.
    func restore(_ backup: [String]) {
        var seen = Set<String>()
        defaults.set((backup + ordered()).filter { seen.insert($0).inserted }, forKey: key)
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
