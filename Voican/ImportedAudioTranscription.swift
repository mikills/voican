import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
protocol AudioFileChoosing {
    func chooseAudioFile() -> URL?
}

@MainActor
struct AppKitAudioFilePicker: AudioFileChoosing {
    func chooseAudioFile() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Transcribe Audio File"
        panel.message = "Choose an audio file to transcribe with your selected local Whisper model."
        panel.prompt = "Transcribe"
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        return panel.runModal() == .OK ? panel.url : nil
    }
}

@MainActor
final class AudioFileImportCoordinator {
    var onPhaseChange: ((DictationPhase) -> Void)?
    var onFailure: ((AppFailure) -> Void)?
    var onTranscriptProduced: ((String, String) -> Void)?

    private let filePicker: any AudioFileChoosing
    private let transcriber: any SpeechTranscriber
    private let inserter: any TextInserting
    private let settingsProvider: () -> AppSettings
    private let logger: AppLogger

    private var transcriptionTask: Task<Void, Never>?
    private var activeRequestID: UUID?

    var isActive: Bool { activeRequestID != nil }

    init(
        filePicker: any AudioFileChoosing,
        transcriber: any SpeechTranscriber,
        inserter: any TextInserting,
        settingsProvider: @escaping () -> AppSettings,
        logger: AppLogger
    ) {
        self.filePicker = filePicker
        self.transcriber = transcriber
        self.inserter = inserter
        self.settingsProvider = settingsProvider
        self.logger = logger
    }

    func start() {
        guard transcriptionTask == nil, let audioFileURL = filePicker.chooseAudioFile() else {
            return
        }

        let requestID = UUID()
        activeRequestID = requestID
        onPhaseChange?(.processing)
        logger.event(
            .transcription,
            "audio_file_import_start",
            metadata: ["extension": audioFileURL.pathExtension.lowercased()]
        )

        transcriptionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let isSecurityScoped = audioFileURL.startAccessingSecurityScopedResource()
            defer {
                if isSecurityScoped {
                    audioFileURL.stopAccessingSecurityScopedResource()
                }
            }

            do {
                let settings = settingsProvider()
                try await transcriber.warmup(model: settings.selectedModel)
                try Task.checkCancellation()
                let result = try await transcriber.transcribe(
                    audioFileURL: audioFileURL,
                    model: settings.selectedModel,
                    autoPunctuation: settings.autoPunctuation
                )
                try Task.checkCancellation()
                guard activeRequestID == requestID else { return }

                onPhaseChange?(.inserting)
                var copySettings = settings
                copySettings.insertionMode = .copyOnly
                try await inserter.insert(text: result.text, settings: copySettings)
                try Task.checkCancellation()
                guard activeRequestID == requestID else { return }

                transcriptionTask = nil
                activeRequestID = nil
                onTranscriptProduced?(result.text, result.preview)
                onPhaseChange?(.success)
                logger.event(
                    .transcription,
                    "audio_file_import_complete",
                    metadata: ["characters": String(result.text.count)]
                )
            } catch is CancellationError {
                finishCancellation(requestID: requestID)
            } catch let failure as AppFailure {
                finishFailure(failure, requestID: requestID)
            } catch {
                finishFailure(
                    .transcriptionFailed(FailureDetails(error.localizedDescription)),
                    requestID: requestID
                )
            }
        }
    }

    func cancel() {
        guard activeRequestID != nil else { return }
        activeRequestID = nil
        transcriptionTask?.cancel()
        transcriptionTask = nil
        onPhaseChange?(.idle)
        logger.event(.transcription, "audio_file_import_cancel")

        Task { @MainActor [inserter, transcriber] in
            await transcriber.cancel()
            await inserter.cancel()
        }
    }

    private func finishCancellation(requestID: UUID) {
        guard activeRequestID == requestID else { return }
        transcriptionTask = nil
        activeRequestID = nil
        onPhaseChange?(.idle)
    }

    private func finishFailure(_ failure: AppFailure, requestID: UUID) {
        guard activeRequestID == requestID else { return }
        transcriptionTask = nil
        activeRequestID = nil
        onFailure?(failure)
    }
}
