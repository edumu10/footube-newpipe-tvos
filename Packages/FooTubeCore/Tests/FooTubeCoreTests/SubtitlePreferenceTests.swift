import FooTubeCore
import Testing

@Suite("Remembered subtitle language")
struct SubtitlePreferenceTests {
    @Test(arguments: [
        ("es", ["en", "es-419", "es"], 2),
        ("es", ["en", "es-419"], 1),
        ("es-419", ["en", "es-ES", "es"], 2),
        ("es-419", ["en", "es-ES"], 1),
        ("ES", ["en", "es"], 1),
        ("pt-BR", ["pt-PT", "pt-BR"], 1),
    ] as [(String, [String], Int)])
    func `the exact language wins, then another variant of it`(preferred: String, tags: [String], index: Int) {
        #expect(SubtitlePreference.index(of: preferred, in: tags) == index)
    }

    @Test func `another language is never chosen`() {
        #expect(SubtitlePreference.index(of: "es", in: ["en", nil, "est", "eo"]) == nil)
        #expect(SubtitlePreference.index(of: "es", in: []) == nil)
    }
}
