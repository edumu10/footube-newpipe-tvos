import FooTubeCore
import Foundation
import Testing

@Suite("Playback speed per channel")
struct ChannelSpeedsTests {
    private func freshDefaults() -> UserDefaults {
        let suite = "footube-speeds-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func `each channel keeps its own speed`() {
        let defaults = freshDefaults()
        ChannelSpeeds(defaults: defaults).set(1.5, for: "A")
        ChannelSpeeds(defaults: defaults).set(0.5, for: "B")
        #expect(ChannelSpeeds(defaults: defaults).speed(for: "A") == 1.5)
        #expect(ChannelSpeeds(defaults: defaults).speed(for: "B") == 0.5)
        #expect(ChannelSpeeds(defaults: defaults).speed(for: "C") == 1)
        ChannelSpeeds(defaults: defaults).set(1, for: "A")
        #expect(ChannelSpeeds(defaults: defaults).speed(for: "A") == 1)
    }

    @Test(arguments: [0, -1, 60, .nan] as [Float])
    func `pause, rewind and scanning rates are never kept`(rate: Float) {
        let speeds = ChannelSpeeds(defaults: freshDefaults())
        speeds.set(1.25, for: "A")
        speeds.set(rate, for: "A")
        #expect(speeds.speed(for: "A") == 1.25)
    }
}
