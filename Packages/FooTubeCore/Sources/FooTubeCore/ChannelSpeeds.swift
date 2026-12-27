import Foundation

/// The playback speed chosen for each channel. Kept on this device only; normal speed isn't stored.
public struct ChannelSpeeds {
    private let defaults: UserDefaults
    private let key = "channelSpeeds.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 1 unless another speed was chosen.
    public func speed(for channelID: String) -> Float {
        stored()[channelID].map { Float($0) }.flatMap { Self.isValid($0) ? $0 : nil } ?? 1
    }

    /// Ignores a speed no player control offers, such as 0 (paused).
    public func set(_ speed: Float, for channelID: String) {
        guard Self.isValid(speed) else { return }
        var speeds = stored()
        speeds[channelID] = speed == 1 ? nil : Double(speed)
        defaults.set(speeds, forKey: key)
    }

    private func stored() -> [String: Double] {
        defaults.dictionary(forKey: key) as? [String: Double] ?? [:]
    }

    private static func isValid(_ speed: Float) -> Bool {
        (0.25 ... 4).contains(speed)
    }
}
