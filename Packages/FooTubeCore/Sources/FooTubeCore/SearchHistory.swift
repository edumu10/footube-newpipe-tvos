import Foundation

/// The last searches, newest first. Kept on this device only.
public struct SearchHistory {
    public static let limit = 10

    private let defaults: UserDefaults
    private let key = "searchHistory.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func queries() -> [String] {
        defaults.stringArray(forKey: key) ?? []
    }

    /// Moves the query to the front; one that differs only in case replaces the earlier one.
    public func add(_ query: String) {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let others = queries().filter { $0.compare(text, options: .caseInsensitive) != .orderedSame }
        defaults.set(Array(([text] + others).prefix(Self.limit)), forKey: key)
    }

    public func clear() {
        defaults.removeObject(forKey: key)
    }
}
