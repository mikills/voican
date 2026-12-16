import FluidAudio
import Foundation
import XCTest

@testable import Voican

final class CohereTranscriberTests: XCTestCase {
    /// `ModelChoice.requiredFiles` decides whether Nano counts as installed and which files are
    /// downloaded. If a FluidAudio update loads differently named files, this fails before a
    /// build ships that reports the model as present and then cannot load it.
    func testRequiredFilesAreTheOnesFluidAudioLoads() {
        XCTAssertEqual(
            Set(ModelChoice.cohereNano.requiredFiles),
            [
                ModelNames.CohereTranscribe.encoderV3CompiledFile,
                ModelNames.CohereTranscribe.decoderCacheExternalV4CompiledFile,
                ModelNames.CohereTranscribe.vocab,
            ]
        )
    }

    func testDownloadFetchesOnlyTheRequiredFiles() {
        let wantedPaths = CohereNanoModelDownloader.remotePaths(for: .cohereNano)
        func isWanted(_ path: String) -> Bool {
            CohereNanoModelDownloader.isWanted(path, wantedPaths: wantedPaths)
        }

        XCTAssertTrue(isWanted("q8/vocab.json"))
        XCTAssertTrue(isWanted("q8/cohere_encoder_v3.mlmodelc/model.mil"))
        XCTAssertTrue(isWanted("q8/cohere_decoder_cache_external_v4.mlmodelc/weights/weight.bin"))

        XCTAssertFalse(isWanted("q8/cohere_encoder_v3.mlpackage/Manifest.json"), "Uncompiled source")
        XCTAssertFalse(isWanted("q8/cohere_encoder_v2.mlmodelc/model.mil"), "Older export")
        XCTAssertFalse(isWanted("q8/cohere_alignment_head.mlmodelc/model.mil"), "Word-timing head")
        XCTAssertFalse(isWanted("f16/vocab.json"), "Another precision variant")
        XCTAssertFalse(isWanted("vocab.json"), "Outside the variant folder")
    }

    func testWarmupReportsModelUnavailableWhenFilesAreMissing() async {
        let emptyDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let transcriber = CohereTranscriber(logger: AppLogger(), modelDirectory: { _ in emptyDirectory })

        do {
            try await transcriber.warmup(model: .cohereNano)
            XCTFail("Expected modelUnavailable to be thrown.")
        } catch {
            XCTAssertEqual(
                error as? AppFailure,
                .modelUnavailable(FailureDetails("Expected local model files at \(emptyDirectory.path)."))
            )
        }
    }

    /// Runs the real model. Skipped unless the environment points at a model folder and a recording:
    ///
    ///     TEST_RUNNER_VOICAN_COHERE_MODEL_DIR=/path/to/cohere-transcribe-2.0-nano-q8
    ///     TEST_RUNNER_VOICAN_COHERE_AUDIO_FILE=/path/to/speech.wav
    ///     TEST_RUNNER_VOICAN_COHERE_EXPECTED_WORDS="words the recording contains"
    func testTranscribesARecordingWithTheRealModel() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let modelPath = environment["VOICAN_COHERE_MODEL_DIR"],
            let audioPath = environment["VOICAN_COHERE_AUDIO_FILE"],
            let expectedWords = environment["VOICAN_COHERE_EXPECTED_WORDS"]
        else {
            throw XCTSkip("Set VOICAN_COHERE_MODEL_DIR, VOICAN_COHERE_AUDIO_FILE and VOICAN_COHERE_EXPECTED_WORDS.")
        }

        let modelDirectory = URL(fileURLWithPath: modelPath, isDirectory: true)
        let transcriber = CohereTranscriber(logger: AppLogger(), modelDirectory: { _ in modelDirectory })

        try await transcriber.warmup(model: .cohereNano)
        let result = try await transcriber.transcribe(
            audioFileURL: URL(fileURLWithPath: audioPath),
            model: .cohereNano,
            autoPunctuation: true
        )

        let transcriptWords = Self.words(in: result.text)
        for word in Self.words(in: expectedWords) {
            XCTAssertTrue(transcriptWords.contains(word), "Missing \"\(word)\" in: \(result.text)")
        }
        XCTAssertEqual(result.segments.count, 1)

        // A second request after an unload has to reload the model rather than reuse stale state.
        await transcriber.unload()
        let reloaded = try await transcriber.transcribe(
            audioFileURL: URL(fileURLWithPath: audioPath),
            model: .cohereNano,
            autoPunctuation: true
        )
        XCTAssertEqual(reloaded.text, result.text)
    }

    /// Downloads about 530 MB from the Hugging Face Hub. Skipped unless the environment names
    /// an empty folder to download into:
    ///
    ///     TEST_RUNNER_VOICAN_COHERE_DOWNLOAD_DIR=/path/to/empty/folder
    func testDownloadProducesAFolderTheAppAcceptsWithNothingExtra() async throws {
        guard let downloadPath = ProcessInfo.processInfo.environment["VOICAN_COHERE_DOWNLOAD_DIR"] else {
            throw XCTSkip("Set VOICAN_COHERE_DOWNLOAD_DIR.")
        }
        let stagingRoot = URL(fileURLWithPath: downloadPath, isDirectory: true)

        let modelDirectory = try await CohereNanoModelDownloader.download(
            .cohereNano,
            into: stagingRoot,
            progressHandler: nil
        )

        XCTAssertTrue(AppSettings.isValidModelDirectory(modelDirectory, for: .cohereNano))
        let downloadedNames = try FileManager.default.contentsOfDirectory(atPath: modelDirectory.path)
            .filter { !$0.hasPrefix(".") }
        XCTAssertEqual(Set(downloadedNames), Set(ModelChoice.cohereNano.requiredFiles))
    }

    private static func words(in text: String) -> Set<String> {
        Set(
            text.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
        )
    }
}
