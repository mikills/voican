import FluidAudio
import Foundation

/// Batch transcription with Cohere Transcribe 2.0 Nano through FluidAudio's Core ML pipeline.
actor CohereTranscriber: EngineSpeechTranscriber {
    typealias ModelDirectoryResolver = @Sendable (ModelChoice) -> URL

    private let logger: AppLogger
    private let modelDirectory: ModelDirectoryResolver
    private let pipeline = CoherePipeline()
    private var models: CoherePipeline.LoadedModels?
    private var loadTask: Task<CoherePipeline.LoadedModels, Error>?
    // Bumped by `unload()` so a load that finishes afterwards is not kept in memory.
    private var loadGeneration = 0
    private var activeTranscriptionTask: Task<TranscriptionResult, Error>?

    init(
        logger: AppLogger,
        modelDirectory: @escaping ModelDirectoryResolver = { AppSettings.resolvedModelDirectory(for: $0) }
    ) {
        self.logger = logger
        self.modelDirectory = modelDirectory
    }

    func warmup(model: ModelChoice) async throws {
        logger.debug(.transcription, "cohere_warmup_prepare", metadata: ["model": model.rawValue])
        _ = try await loadedModels(for: model)
    }

    func transcribe(
        audioFileURL: URL,
        model: ModelChoice,
        autoPunctuation: Bool
    ) async throws -> TranscriptionResult {
        let models = try await loadedModels(for: model)
        let pipeline = self.pipeline
        let logger = self.logger

        let task = Task<TranscriptionResult, Error> {
            let samples = try AudioConverter().resampleAudioFile(audioFileURL)
            try Task.checkCancellation()

            // No language is passed, so the model detects it, as the Whisper path does.
            let result = try await pipeline.transcribeLong(
                audio: samples,
                models: models,
                language: nil,
                transcriptMode: .verbatim
            )
            try Task.checkCancellation()

            if result.cappedWindows > 0 {
                // A window ran out of decoder tokens, so the end of that stretch of speech is missing.
                logger.error(
                    .transcription,
                    "cohere_window_token_budget_exhausted",
                    metadata: ["windows": "\(result.cappedWindows)"]
                )
            }

            let baseText = TranscriptFormatting.normalizeWhitespace(result.text)
            let duration = TimeInterval(samples.count) / TimeInterval(CohereAsrConfig.sampleRate)
            let segments =
                baseText.isEmpty
                ? []
                : [TranscriptionSegment(startTime: 0, endTime: duration, text: baseText)]

            logger.debug(
                .transcription,
                "cohere_transcription_finished",
                metadata: [
                    "audioSeconds": String(format: "%.1f", duration),
                    "inferenceSeconds": String(format: "%.2f", result.totalSeconds),
                ]
            )

            return TranscriptionResult(
                text: TranscriptFormatting.finalText(baseText, autoPunctuation: autoPunctuation),
                segments: segments
            )
        }

        activeTranscriptionTask = task
        defer { activeTranscriptionTask = nil }

        return try await task.value
    }

    func cancel() async {
        activeTranscriptionTask?.cancel()
        activeTranscriptionTask = nil
    }

    func unload() async {
        loadGeneration += 1
        loadTask = nil
        models = nil
    }

    private func loadedModels(for model: ModelChoice) async throws -> CoherePipeline.LoadedModels {
        if let models {
            return models
        }
        // Warmup and a first transcription can overlap; both wait on the same load.
        if let loadTask {
            return try await loadTask.value
        }

        let directory = modelDirectory(model)
        guard AppSettings.isValidModelDirectory(directory, for: model) else {
            throw AppFailure.modelUnavailable(
                FailureDetails("Expected local model files at \(directory.path)."))
        }

        let generation = loadGeneration
        let task = Task {
            // Dictation does not use word timings, so the alignment heads stay unloaded.
            try await CoherePipeline.loadModels(
                encoderDir: directory,
                decoderDir: directory,
                vocabDir: directory,
                model: .transcribe2Nano,
                wordTimestamps: false
            )
        }
        loadTask = task

        do {
            let loaded = try await task.value
            if loadGeneration == generation {
                models = loaded
                loadTask = nil
            }
            return loaded
        } catch {
            if loadGeneration == generation {
                loadTask = nil
            }
            throw error
        }
    }
}

/// Downloads the Core ML files Cohere Transcribe 2.0 Nano needs from the Hugging Face Hub.
enum CohereNanoModelDownloader {
    static let repositoryPath = "FluidInference/cohere-transcribe-2.0-nano-coreml"
    /// The Hub commit the app was tested against. A mutable branch could change the files under a
    /// released build, so downloads stay on this commit until it is bumped on purpose.
    /// `Scripts/bundle-model.sh` pins the same commit for packaged builds; bump both together.
    static let revision = "79acae34e5ca9a7f6c21615788db8fd67305423e"
    /// INT8 encoder with an FP16 decoder.
    static let variantFolder = "q8"

    /// - Returns: The folder inside `stagingRoot` that holds the downloaded model files.
    static func download(
        _ model: ModelChoice,
        into stagingRoot: URL,
        progressHandler: (@Sendable (Double?) -> Void)?
    ) async throws -> URL {
        ModelRegistry.revisionOverrides[repositoryPath] = revision
        let wantedPaths = remotePaths(for: model)

        try await ModelHub.download(
            .cohereTranscribe2NanoCoreml,
            subdirectory: variantFolder,
            to: stagingRoot,
            progressHandler: { progress in
                progressHandler?(progress.fractionCompleted)
            },
            shouldSkip: { remotePath in
                !isWanted(remotePath, wantedPaths: wantedPaths)
            }
        )

        return stagingRoot.appendingPathComponent(variantFolder, isDirectory: true)
    }

    static func remotePaths(for model: ModelChoice) -> [String] {
        model.requiredFiles.map { "\(variantFolder)/\($0)" }
    }

    /// The Hub folder also holds older exports, `.mlpackage` sources and word-timing heads.
    /// Only the required files and what sits inside them are fetched.
    static func isWanted(_ remotePath: String, wantedPaths: [String]) -> Bool {
        wantedPaths.contains { remotePath == $0 || remotePath.hasPrefix($0 + "/") }
    }
}
