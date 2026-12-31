import Foundation

public extension ResolveError {
    /// Whether the same video may load at another attempt. Not if YouTube says it can't be played.
    var isWorthRetrying: Bool {
        switch self {
        case .noPlayableStream, .extractionFailed: true
        case .unavailable: false
        }
    }
}

public extension StreamResolver {
    /// Resolves the video, with a second attempt after `delay` if the first one fails for a reason that
    /// may pass. Throws the error of the last attempt.
    func resolveRetryingOnce(_ videoID: VideoID, delay: Duration = .seconds(2)) async throws(ResolveError) -> ResolvedStream {
        do throws(ResolveError) {
            return try await resolve(videoID)
        } catch {
            guard error.isWorthRetrying else { throw error }
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { throw error }
        }
        return try await resolve(videoID)
    }
}
