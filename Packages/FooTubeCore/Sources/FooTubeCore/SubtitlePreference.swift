import Foundation

/// Picks the subtitle track for the remembered language.
public enum SubtitlePreference {
    /// Index of the track to turn on: the same tag, else the same language, a track without a region
    /// first ("es" for "es-419" and the other way round). Nil if the video has none in that language.
    public static func index(of preferred: String, in tags: [String?]) -> Int? {
        let wanted = preferred.lowercased()
        let candidates = tags.map { $0?.lowercased() }
        let language = language(of: wanted)
        return candidates.firstIndex(of: wanted)
            ?? candidates.firstIndex(of: language)
            ?? candidates.firstIndex { $0.map(Self.language) == language }
    }

    private static func language(of tag: String) -> String {
        String(tag.prefix { $0 != "-" && $0 != "_" })
    }
}
