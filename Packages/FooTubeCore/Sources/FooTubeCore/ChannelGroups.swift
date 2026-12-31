import Foundation

/// A user-made group of channels, e.g. by topic. A channel can be in several.
public struct ChannelGroup: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public var name: String
    /// Channel IDs. An unsubscribed channel stays listed, so subscribing again brings it back.
    public var channels: Set<String>

    public init(id: String = UUID().uuidString, name: String, channels: Set<String> = []) {
        self.id = id
        self.name = name
        self.channels = channels
    }
}

/// The channel groups, in the order they were made. Kept on this device only.
public struct ChannelGroups {
    private let defaults: UserDefaults
    private let key = "channelGroups.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func groups() -> [ChannelGroup] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([ChannelGroup].self, from: $0) } ?? []
    }

    /// Makes a group with one channel; a group of that name (in any case) gets the channel instead.
    /// Does nothing without a name.
    public func create(_ name: String, with channelID: String) throws {
        guard let name = Self.cleaned(name) else { return }
        var groups = groups()
        if let index = Self.index(of: name, in: groups) {
            groups[index].channels.insert(channelID)
        } else {
            groups.append(ChannelGroup(name: name, channels: [channelID]))
        }
        try save(groups)
    }

    /// Does nothing without a name.
    public func rename(_ groupID: String, to name: String) throws {
        guard let name = Self.cleaned(name) else { return }
        try update(groupID) { $0.name = name }
    }

    /// Adds the channel to the group, or takes it out.
    public func toggle(_ channelID: String, in groupID: String) throws {
        try update(groupID) { group in
            if group.channels.remove(channelID) == nil {
                group.channels.insert(channelID)
            }
        }
    }

    /// Deletes the group only; its channels stay subscribed.
    public func delete(_ groupID: String) throws {
        try save(groups().filter { $0.id != groupID })
    }

    /// For `AppBackup`: adds the missing groups; one with the same ID or name (in any case) gets the
    /// backup's channels too.
    func restore(_ backup: [ChannelGroup]) throws {
        var groups = groups()
        for group in backup {
            guard let name = Self.cleaned(group.name) else { continue }
            if let index = groups.firstIndex(where: { $0.id == group.id }) ?? Self.index(of: name, in: groups) {
                groups[index].channels.formUnion(group.channels)
            } else {
                groups.append(ChannelGroup(id: group.id, name: name, channels: group.channels))
            }
        }
        try save(groups)
    }

    private static func index(of name: String, in groups: [ChannelGroup]) -> Int? {
        groups.firstIndex { $0.name.compare(name, options: .caseInsensitive) == .orderedSame }
    }

    private func update(_ groupID: String, _ change: (inout ChannelGroup) -> Void) throws {
        var groups = groups()
        guard let index = groups.firstIndex(where: { $0.id == groupID }) else { return }
        change(&groups[index])
        try save(groups)
    }

    private func save(_ groups: [ChannelGroup]) throws {
        try defaults.set(JSONEncoder().encode(groups), forKey: key)
    }

    private static func cleaned(_ name: String) -> String? {
        let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
