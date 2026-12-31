import FooTubeCore
import Testing

struct SleepTimerTests {
    @Test func durations() {
        #expect(SleepTimer.endOfVideo.duration == nil)
        #expect(SleepTimer.thirtyMinutes.duration == .seconds(1800))
        #expect(SleepTimer.sixtyMinutes.duration == .seconds(3600))
    }

    @Test func onlyATimeOutlastsThePlayer() {
        #expect(SleepTimer.allCases.filter(\.outlastsPlayer) == [.thirtyMinutes, .sixtyMinutes])
    }

    @Test func actionWhenDue() {
        #expect(SleepTimer.actionWhenDue(isVideoOver: false) == .pause)
        #expect(SleepTimer.actionWhenDue(isVideoOver: true) == .close)
        #expect(SleepTimer.actionWhenDue(isVideoOver: nil) == .nothing)
    }
}
