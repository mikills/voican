import Foundation
import XCTest

@testable import Voican

final class SpeechTranscriberRouterTests: XCTestCase {
    private let audioURL = URL(fileURLWithPath: "/tmp/voican-router-test.wav")

    func testRequestsGoToTheEngineThatOwnsTheModel() async throws {
        let whisper = RecordingEngine()
        let cohere = RecordingEngine()
        let router = SpeechTranscriberRouter(whisper: whisper, cohere: cohere)

        try await router.warmup(model: .cohereNano)
        _ = try await router.transcribe(audioFileURL: audioURL, model: .cohereNano, autoPunctuation: true)

        XCTAssertEqual(cohere.events, [.warmup(.cohereNano), .transcribe(.cohereNano)])
        XCTAssertEqual(whisper.events, [])
    }

    func testSwitchingEnginesUnloadsThePreviousOne() async throws {
        let whisper = RecordingEngine()
        let cohere = RecordingEngine()
        let router = SpeechTranscriberRouter(whisper: whisper, cohere: cohere)

        try await router.warmup(model: .cohereNano)
        try await router.warmup(model: .whisperLargeV3Turbo)
        try await router.warmup(model: .cohereNano)

        XCTAssertEqual(cohere.events, [.warmup(.cohereNano), .unload, .warmup(.cohereNano)])
        XCTAssertEqual(whisper.events, [.warmup(.whisperLargeV3Turbo), .unload])
    }

    func testChangingModelsWithinAnEngineLeavesUnloadingToThatEngine() async throws {
        let whisper = RecordingEngine()
        let cohere = RecordingEngine()
        let router = SpeechTranscriberRouter(whisper: whisper, cohere: cohere)

        try await router.warmup(model: .whisperSmall)
        try await router.warmup(model: .whisperLargeV3Turbo)

        XCTAssertEqual(whisper.events, [.warmup(.whisperSmall), .warmup(.whisperLargeV3Turbo)])
        XCTAssertEqual(cohere.events, [])
    }

    func testLiveStreamUsesWhisperAndUnloadsCohere() async throws {
        let whisper = RecordingEngine()
        let cohere = RecordingEngine()
        let router = SpeechTranscriberRouter(whisper: whisper, cohere: cohere)

        try await router.warmup(model: .cohereNano)
        _ = try await router.makeLiveStreamTranscriber(
            model: .whisperSmall,
            onConfirmedSegments: { _ in },
            onAudioLevel: { _ in }
        )

        XCTAssertEqual(whisper.events, [.makeLiveStream(.whisperSmall)])
        XCTAssertEqual(cohere.events, [.warmup(.cohereNano), .unload])
    }

    func testLiveStreamRejectsAModelThatCannotStream() async {
        let whisper = RecordingEngine()
        let cohere = RecordingEngine()
        let router = SpeechTranscriberRouter(whisper: whisper, cohere: cohere)

        do {
            _ = try await router.makeLiveStreamTranscriber(
                model: .cohereNano,
                onConfirmedSegments: { _ in },
                onAudioLevel: { _ in }
            )
            XCTFail("Expected liveModelUnavailable to be thrown.")
        } catch {
            XCTAssertEqual(error as? AppFailure, .liveModelUnavailable)
        }

        XCTAssertEqual(whisper.events, [])
        XCTAssertEqual(cohere.events, [])
    }

    func testCancelReachesBothEngines() async {
        let whisper = RecordingEngine()
        let cohere = RecordingEngine()
        let router = SpeechTranscriberRouter(whisper: whisper, cohere: cohere)

        await router.cancel()

        XCTAssertEqual(whisper.events, [.cancel])
        XCTAssertEqual(cohere.events, [.cancel])
    }

    // MARK: - Transcript formatting

    func testAutoPunctuationOffStripsTrailingPunctuation() {
        XCTAssertEqual(TranscriptFormatting.finalText("Hello world.", autoPunctuation: false), "Hello world")
        XCTAssertEqual(TranscriptFormatting.finalText("Really?! ", autoPunctuation: false), "Really")
        XCTAssertEqual(TranscriptFormatting.finalText("Hello world.", autoPunctuation: true), "Hello world.")
    }

    func testAutoPunctuationOffKeepsATranscriptThatIsOnlyPunctuation() {
        XCTAssertEqual(TranscriptFormatting.finalText("...", autoPunctuation: false), "...")
    }

    func testNormalizeWhitespaceCollapsesRunsAndTrims() {
        XCTAssertEqual(TranscriptFormatting.normalizeWhitespace("  Hello \n\n world.\t"), "Hello world.")
    }
}

private final class RecordingEngine: EngineSpeechTranscriber, LiveStreamTranscriberFactoryProviding,
    @unchecked Sendable
{
    enum Event: Equatable {
        case warmup(ModelChoice)
        case transcribe(ModelChoice)
        case makeLiveStream(ModelChoice)
        case unload
        case cancel
    }

    private let lock = NSLock()
    private var recordedEvents: [Event] = []

    var events: [Event] {
        lock.withLock { recordedEvents }
    }

    private func record(_ event: Event) {
        lock.withLock { recordedEvents.append(event) }
    }

    func warmup(model: ModelChoice) async throws {
        record(.warmup(model))
    }

    func transcribe(
        audioFileURL: URL,
        model: ModelChoice,
        autoPunctuation: Bool
    ) async throws -> TranscriptionResult {
        record(.transcribe(model))
        return TranscriptionResult(text: "stub", segments: [])
    }

    func cancel() async {
        record(.cancel)
    }

    func unload() async {
        record(.unload)
    }

    func makeLiveStreamTranscriber(
        model: ModelChoice,
        onConfirmedSegments: @escaping LiveConfirmedSegmentsHandler,
        onAudioLevel: @escaping LiveAudioLevelHandler
    ) async throws -> any LiveStreamTranscribing {
        record(.makeLiveStream(model))
        return FakeLiveStreamTranscriber(onStart: {}, onStop: {})
    }
}
