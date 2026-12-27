import FooTubeCore
import Foundation
import Testing

@Suite("Search history")
struct SearchHistoryTests {
    private func freshHistory() -> SearchHistory {
        let suite = "footube-searches-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return SearchHistory(defaults: defaults)
    }

    @Test func `newest first, without duplicates or blanks`() {
        let history = freshHistory()
        for query in ["blender", "lego", "  ", " Blender "] {
            history.add(query)
        }
        #expect(history.queries() == ["Blender", "lego"])
        history.clear()
        #expect(history.queries().isEmpty)
    }

    @Test func `only the last ten are kept`() {
        let history = freshHistory()
        for index in 0 ..< 12 {
            history.add("query \(index)")
        }
        #expect(history.queries() == (2 ..< 12).reversed().map { "query \($0)" })
    }
}
