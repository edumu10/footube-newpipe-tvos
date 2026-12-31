@testable import FooTubeCore
import Foundation
import Testing

struct TabBarRecoveryTests {
    private let start = Date(timeIntervalSince1970: 1_798_659_000)

    @Test func `the last recovery is kept, with what came before it`() throws {
        try withStore { store, defaults in
            #expect(store.load() == nil)
            store.record(TabBarRecovery(date: start + 45, problems: [.hidden, .transparent(percent: 0), .offScreen(y: -140)], playerClosed: start, becameActive: nil))
            let saved = try #require(store.load())
            #expect(saved.problems == [.hidden, .transparent(percent: 0), .offScreen(y: -140)])
            #expect(saved.sincePlayer == 45)
            #expect(saved.sinceActive == nil)
            #expect(saved.count == 1)

            defaults.set(Data("no".utf8), forKey: "lastTabBarRecovery.v1")
            #expect(store.load() == nil)
        }
    }

    @Test func `focus moves right after a recovery are part of it`() throws {
        try withStore { store, _ in
            store.record(TabBarRecovery(date: start, problems: [.hidden], playerClosed: nil, becameActive: nil))
            store.record(TabBarRecovery(date: start + 2, problems: [.offScreen(y: -10)], playerClosed: nil, becameActive: nil))
            #expect(store.load()?.problems == [.hidden])
            #expect(store.load()?.count == 1)

            store.record(TabBarRecovery(date: start + 60, problems: [.viewHidden], playerClosed: nil, becameActive: nil))
            #expect(store.load()?.problems == [.viewHidden])
            #expect(store.load()?.count == 2)
        }
    }

    private func withStore(_ body: (LastTabBarRecovery, UserDefaults) throws -> Void) throws {
        let suite = "footube-tab-bar-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(LastTabBarRecovery(defaults: defaults), defaults)
    }
}
