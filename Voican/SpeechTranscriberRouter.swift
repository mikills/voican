import Foundation

/// A transcriber backed by one inference engine. The router unloads an engine when another
/// takes over, so only one model family sits in memory at a time.
protocol EngineSpeechTranscriber: SpeechTranscriber {
    func unload() async
}

/// Text cleanup every engine applies the same way, so a setting behaves identically across models.
enum TranscriptFormatting {
    static func normalizeWhitespace(_ text: String) -> String {
        text
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func stripTrailingPunctuation(from text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = result.last, " .!?".contains(last) {
            result.removeLast()
        }
        return result
    }

    /// Applies the auto-punctuation setting. A transcript that is only punctuation is kept as is
    /// rather than reduced to nothing.
    static func finalText(_ baseText: String, autoPunctuation: Bool) -> String {
        guard !autoPunctuation else { return baseText }
        let stripped = stripTrailingPunctuation(from: baseText)
        return stripped.isEmpty ? baseText : stripped
    }
}

/// Sends each request to the engine that owns the requested model.
actor SpeechTranscriberRouter: SpeechTranscriber, LiveStreamTranscriberFactoryProviding {
    typealias LiveCapableEngine = any EngineSpeechTranscriber & LiveStreamTranscriberFactoryProviding

    private let whisper: LiveCapableEngine
    private let cohere: any EngineSpeechTranscriber
    private var activeEngine: ModelChoice.Engine?

    init(whisper: LiveCapableEngine, cohere: any EngineSpeechTranscriber) {
        self.whisper = whisper
        self.cohere = cohere
    }

    func warmup(model: ModelChoice) async throws {
        try await activate(model.engine).warmup(model: model)
    }

    func transcribe(
        audioFileURL: URL,
        model: ModelChoice,
        autoPunctuation: Bool
    ) async throws -> TranscriptionResult {
        try await activate(model.engine).transcribe(
            audioFileURL: audioFileURL,
            model: model,
            autoPunctuation: autoPunctuation
        )
    }

    func cancel() async {
        await whisper.cancel()
        await cohere.cancel()
    }

    func makeLiveStreamTranscriber(
        model: ModelChoice,
        onConfirmedSegments: @escaping LiveConfirmedSegmentsHandler,
        onAudioLevel: @escaping LiveAudioLevelHandler
    ) async throws -> any LiveStreamTranscribing {
        guard model.supportsLiveDictation else {
            throw AppFailure.liveModelUnavailable
        }
        _ = await activate(.whisperKit)
        return try await whisper.makeLiveStreamTranscriber(
            model: model,
            onConfirmedSegments: onConfirmedSegments,
            onAudioLevel: onAudioLevel
        )
    }

    private func activate(_ engine: ModelChoice.Engine) async -> any EngineSpeechTranscriber {
        // Record the switch before suspending so a second caller sees the new engine.
        let previousEngine = activeEngine
        activeEngine = engine
        if let previousEngine, previousEngine != engine {
            await transcriber(for: previousEngine).unload()
        }
        return transcriber(for: engine)
    }

    private func transcriber(for engine: ModelChoice.Engine) -> any EngineSpeechTranscriber {
        switch engine {
        case .cohere:
            return cohere
        case .whisperKit:
            return whisper
        }
    }
}
