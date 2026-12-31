import Foundation

/// The last time the Apple TV's tab bar was away and had to be brought back, for finding out why.
public struct TabBarRecovery: Codable, Hashable, Sendable {
    /// What was wrong with the bar, before bringing it back.
    public enum Problem: Codable, Hashable, Sendable {
        /// tvOS had it down as hidden.
        case hidden
        /// Its view, or one around it, was hidden.
        case viewHidden
        case transparent(percent: Int)
        case offScreen(y: Int)
    }

    /// Bringing the bar back can take several focus moves; within this time they count as one.
    static let sameRecovery: TimeInterval = 10

    public let date: Date
    public let problems: [Problem]
    /// Seconds since a video was closed; nil if none was since the app started.
    public let sincePlayer: Int?
    /// Seconds since the app was opened or came back to the front.
    public let sinceActive: Int?
    /// How many times it has happened on this Apple TV, this one included.
    public let count: Int

    public init(date: Date, problems: [Problem], playerClosed: Date?, becameActive: Date?, count: Int = 1) {
        self.date = date
        self.problems = problems
        sincePlayer = playerClosed.map { Int(date.timeIntervalSince($0)) }
        sinceActive = becameActive.map { Int(date.timeIntervalSince($0)) }
        self.count = count
    }

    fileprivate init(_ other: TabBarRecovery, count: Int) {
        date = other.date
        problems = other.problems
        sincePlayer = other.sincePlayer
        sinceActive = other.sinceActive
        self.count = count
    }
}

/// Keeps the last recovery on this device only.
public struct LastTabBarRecovery {
    private let defaults: UserDefaults
    private let key = "lastTabBarRecovery.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Unreadable data counts as none.
    public func load() -> TabBarRecovery? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(TabBarRecovery.self, from: $0) }
    }

    /// Saves `recovery`, counted on from the one before. One right after the last is part of it: the
    /// first says best what was wrong.
    public func record(_ recovery: TabBarRecovery) {
        let last = load()
        if let last, (0 ..< TabBarRecovery.sameRecovery).contains(recovery.date.timeIntervalSince(last.date)) { return }
        guard let data = try? JSONEncoder().encode(TabBarRecovery(recovery, count: (last?.count ?? 0) + 1)) else { return }
        defaults.set(data, forKey: key)
    }
}
