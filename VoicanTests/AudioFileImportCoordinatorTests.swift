import Foundation
import XCTest

@testable import Voican

@MainActor
final class AudioFileImportCoordinatorTests: XCTestCase {
    func testSuccessfulImportCopiesTranscriptAndPublishesFocusedPhases() async {
        let fileURL = URL(fileURLWithPath: "/tmp/example.wav")
        let picker = StubAudioFilePicker(url: fileURL)
        let transcriber = StubAudioFileSpeechTranscriber(
            result: .success(TranscriptionResult(text: "Imported words", segments: []))
        )
        let inserter = FakeTextInserter()
        var settings = AppSettings()
        settings.selectedModel = .whisperLargeV3Turbo
        settings.autoPunctuation = false
        settings.insertionMode = .pasteIntoActiveApp
        let coordinator = AudioFileImportCoordinator(
            filePicker: picker,
            transcriber: transcriber,
            inserter: inserter,
            settingsProvider: { settings },
            logger: AppLogger()
        )
        var phases: [DictationPhase] = []
        var transcript: String?
        coordinator.onPhaseChange = { phases.append($0) }
        coordinator.onTranscriptProduced = { value, _ in transcript = value }

        coordinator.start()
        await waitUntil { phases.last == .success }
        let requests = await transcriber.receivedRequests()

        XCTAssertEqual(phases, [.processing, .inserting, .success])
        XCTAssertEqual(transcript, "Imported words")
        XCTAssertEqual(inserter.insertedTexts, ["Imported words"])
        XCTAssertEqual(inserter.insertedSettings.first?.insertionMode, .copyOnly)
        XCTAssertEqual(
            requests,
            [
                .init(
                    audioFileURL: fileURL,
                    model: .whisperLargeV3Turbo,
                    autoPunctuation: false
                )
            ]
        )
    }

    func testCancelledPickerDoesNotStartWorkOrPublishAPhase() async {
        let transcriber = StubAudioFileSpeechTranscriber(
            result: .success(TranscriptionResult(text: "unused", segments: []))
        )
        let coordinator = AudioFileImportCoordinator(
            filePicker: StubAudioFilePicker(url: nil),
            transcriber: transcriber,
            inserter: FakeTextInserter(),
            settingsProvider: { AppSettings() },
            logger: AppLogger()
        )
        var phases: [DictationPhase] = []
        coordinator.onPhaseChange = { phases.append($0) }

        coordinator.start()
        await Task.yield()
        let requests = await transcriber.receivedRequests()

        XCTAssertTrue(phases.isEmpty)
        XCTAssertTrue(requests.isEmpty)
        XCTAssertFalse(coordinator.isActive)
    }

    func testFailureIsMappedWithoutAttemptingInsertion() async {
        let expectedFailure = AppFailure.transcriptionFailed(FailureDetails("bad audio"))
        let inserter = FakeTextInserter()
        let coordinator = AudioFileImportCoordinator(
            filePicker: StubAudioFilePicker(url: URL(fileURLWithPath: "/tmp/bad.wav")),
            transcriber: StubAudioFileSpeechTranscriber(result: .failure(expectedFailure)),
            inserter: inserter,
            settingsProvider: { AppSettings() },
            logger: AppLogger()
        )
        var failure: AppFailure?
        coordinator.onFailure = { failure = $0 }

        coordinator.start()
        await waitUntil { failure != nil }

        XCTAssertEqual(failure, expectedFailure)
        XCTAssertTrue(inserter.insertedTexts.isEmpty)
        XCTAssertFalse(coordinator.isActive)
    }

    private func waitUntil(
        timeout: Duration = .milliseconds(500),
        _ condition: @escaping @MainActor () -> Bool
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while !condition(), clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(condition())
    }
}

@MainActor
private struct StubAudioFilePicker: AudioFileChoosing {
    let url: URL?

    func chooseAudioFile() -> URL? { url }
}

private actor StubAudioFileSpeechTranscriber: SpeechTranscriber {
    struct Request: Equatable, Sendable {
        let audioFileURL: URL
        let model: ModelChoice
        let autoPunctuation: Bool
    }

    private let result: Result<TranscriptionResult, AppFailure>
    private var requests: [Request] = []

    init(result: Result<TranscriptionResult, AppFailure>) {
        self.result = result
    }

    func warmup(model: ModelChoice) async throws {}

    func transcribe(
        audioFileURL: URL,
        model: ModelChoice,
        autoPunctuation: Bool
    ) async throws -> TranscriptionResult {
        requests.append(
            Request(
                audioFileURL: audioFileURL,
                model: model,
                autoPunctuation: autoPunctuation
            )
        )
        return try result.get()
    }

    func cancel() async {}

    func receivedRequests() -> [Request] { requests }
}
