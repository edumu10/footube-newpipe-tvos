import Foundation
import YouTubeKit

/// Why the HLS route, tried first, gave nothing to play.
enum HLSFailure: Hashable {
    case notOffered
    case noPlayableVariant(maxHeight: Int)
    case failed(ResolveError)

    /// For logs and the technical detail.
    var detail: String {
        switch self {
        case .notOffered: "no HLS offered"
        case let .noPlayableVariant(maxHeight): "HLS offered but no H.264 ≤ \(maxHeight)p variant"
        case let .failed(error): "HLS failed (\(error.message))"
        }
    }

    /// The error when there is no muxed file to fall back to. The cause is then the HLS one: most videos
    /// have no muxed file, so lacking it says nothing by itself.
    func withoutMuxed(detail muxed: String) -> ResolveError {
        switch self {
        case .notOffered: .extractionFailed(step: .noHLS, reason: "\(detail); \(muxed)")
        case .noPlayableVariant: .noPlayableStream(detail: "\(detail); \(muxed)")
        case let .failed(.extractionFailed(step, reason)): .extractionFailed(step: step, reason: "HLS: \(reason); \(muxed)")
        case let .failed(error): error
        }
    }

    /// The error when YouTube doesn't serve the muxed file; `status` is nil if there was no answer.
    func withMuxedRefused(itag: Int, status: Int?) -> ResolveError {
        guard let status else {
            return .extractionFailed(step: .network, reason: "muxed itag \(itag): no answer; \(detail)")
        }
        return .extractionFailed(step: .refused, reason: "muxed itag \(itag): HTTP \(status); \(detail)")
    }
}

extension ResolveError {
    /// Finds the step an extraction error comes from.
    init(_ error: any Error) {
        switch error {
        case let error as ResolveError:
            self = error
        case let error as YouTubeKitError:
            let reason = error.errorDescription ?? error.rawValue
            switch error {
            case .videoUnavailable, .videoAgeRestricted, .videoPrivate, .membersOnly, .videoRegionBlocked,
                 .recordingUnavailable, .liveStreamError:
                self = .unavailable(reason: reason)
            case .htmlParseError, .regexMatchError:
                self = .extractionFailed(step: .page, reason: reason)
            case .extractError:
                self = .extractionFailed(step: .noVideo, reason: reason)
            default:
                self = .extractionFailed(reason: reason)
            }
        case is SignatureSolverError:
            self = .extractionFailed(step: .decipher, reason: error.localizedDescription)
        case is DecodingError:
            self = .extractionFailed(step: .page, reason: "unexpected answer")
        case is URLError:
            self = .extractionFailed(step: .network, reason: error.localizedDescription)
        default:
            self = .extractionFailed(reason: error.localizedDescription)
        }
    }
}
