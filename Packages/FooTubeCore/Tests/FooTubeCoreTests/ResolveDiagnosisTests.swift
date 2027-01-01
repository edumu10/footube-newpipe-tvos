@testable import FooTubeCore
import Foundation
import Testing
import YouTubeKit

@Suite("Which step of the extraction failed")
struct ResolveDiagnosisTests {
    private func step(_ error: ResolveError) -> ExtractionStep? {
        guard case let .extractionFailed(step, _) = error else { return nil }
        return step
    }

    @Test func `each extraction error names its step`() {
        let decoding = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "no JSON"))
        #expect(step(ResolveError(URLError(.notConnectedToInternet))) == .network)
        #expect(step(ResolveError(YouTubeKitError.regexMatchError)) == .page)
        #expect(step(ResolveError(YouTubeKitError.htmlParseError)) == .page)
        #expect(step(ResolveError(decoding)) == .page)
        #expect(step(ResolveError(YouTubeKitError.extractError)) == .noVideo)
        #expect(step(ResolveError(SignatureSolverError.evaluationFailed)) == .decipher)
        // The solver wraps its own JSON errors: still deciphering, not the page.
        #expect(step(ResolveError(SignatureSolverError.jsonDecodingFailed(decoding))) == .decipher)
        #expect(step(ResolveError(CancellationError())) == .other)
    }

    @Test func `a video YouTube refuses to play stays unavailable`() {
        guard case .unavailable = ResolveError(YouTubeKitError.videoPrivate) else {
            Issue.record("expected .unavailable")
            return
        }
    }

    @Test func `without a muxed file the cause is the HLS one`() {
        #expect(step(HLSFailure.notOffered.withoutMuxed(detail: "0 streams")) == .noHLS)
        let refused = ResolveError.extractionFailed(step: .refused, reason: "master playlist HTTP 403")
        #expect(step(HLSFailure.failed(refused).withoutMuxed(detail: "0 streams")) == .refused)
        guard case .noPlayableStream = HLSFailure.noPlayableVariant(maxHeight: 1080).withoutMuxed(detail: "0 streams") else {
            Issue.record("expected .noPlayableStream")
            return
        }
    }

    @Test func `a refused file is told apart from no answer`() {
        let refused = HLSFailure.notOffered.withMuxedRefused(itag: 18, status: 403)
        #expect(step(refused) == .refused)
        #expect(refused.message == "Extraction failed [refused]: muxed itag 18: HTTP 403; no HLS offered")
        #expect(step(HLSFailure.notOffered.withMuxedRefused(itag: 18, status: nil)) == .network)
    }

    @Test func `every step is worth a second attempt`() {
        for step in ExtractionStep.allCases {
            #expect(ResolveError.extractionFailed(step: step, reason: "x").isWorthRetrying)
        }
    }
}
