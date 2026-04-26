import Foundation
// WhisperKit brings in swift-transformers transitively for model loading/tokenization.
@preconcurrency import WhisperKit

protocol SpeechTranscriber: Sendable {
    func warmup(model: ModelChoice) async throws
    func transcribe(
        audioFileURL: URL,
        model: ModelChoice,
        autoPunctuation: Bool
    ) async throws -> TranscriptionResult
    func cancel() async
}

actor WhisperKitTranscriber: SpeechTranscriber, LiveStreamTranscriberFactoryProviding {
    func makeLiveStreamTranscriber(
        model: ModelChoice,
        onConfirmedSegments: @escaping LiveConfirmedSegmentsHandler,
        onAudioLevel: @escaping LiveAudioLevelHandler
    ) async throws -> any LiveStreamTranscribing {
        let pipeline = try await pipeline(for: model)
        // AudioStreamTranscriber needs fully-loaded models to produce transcription
        // results. The batch path loads models via warmup(); the live path may arrive
        // here before warmup finishes, so ensure they are loaded now.
        if pipeline.modelState != .loaded {
            try await pipeline.loadModels()
        }
        return WhisperKitLiveStreamTranscriber(
            pipeline: pipeline,
            decodingOptions: Self.liveDecodingOptions(),
            onConfirmedSegments: onConfirmedSegments,
            onAudioLevel: onAudioLevel
        )
    }

    private let logger: AppLogger
    private var activeTranscriptionTask: Task<TranscriptionResult, Error>?
    private var loadedModel: ModelChoice?
    private var pipeline: WhisperKit?

    init(logger: AppLogger) {
        self.logger = logger
    }

    func warmup(model: ModelChoice) async throws {
        let pipeline = try await pipeline(for: model)
        logger.debug(.transcription, "whisperkit_warmup_prepare", metadata: ["model": model.rawValue])

        if pipeline.modelState != .prewarmed && pipeline.modelState != .loaded {
            try await pipeline.prewarmModels()
        }

        if pipeline.modelState != .loaded {
            try await pipeline.loadModels()
        }
    }

    func transcribe(
        audioFileURL: URL,
        model: ModelChoice,
        autoPunctuation: Bool
    ) async throws -> TranscriptionResult {
        let pipeline = try await pipeline(for: model)
        let decodeOptions = Self.defaultDecodingOptions()

        let task = Task<TranscriptionResult, Error> {
            let results = try await pipeline.transcribe(
                audioPath: audioFileURL.path,
                decodeOptions: decodeOptions
            )
            let mergedResult = TranscriptionUtilities.mergeTranscriptionResults(results)
            let mergedFallbackText = Self.normalizeWhitespace(mergedResult.text)
            let segments = Self.deduplicatedSegments(
                mergedResult.segments
                .map {
                    TranscriptionSegment(
                        startTime: TimeInterval($0.start),
                        endTime: TimeInterval($0.end),
                        text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                }
                .sorted { lhs, rhs in
                    if lhs.startTime == rhs.startTime {
                        return lhs.endTime < rhs.endTime
                    }
                    return lhs.startTime < rhs.startTime
                }
            )

            let baseText = Self.assembledTranscriptText(
                windowTexts: results.map(\.text),
                segmentTexts: segments.map(\.text),
                fallbackText: mergedFallbackText
            )

            logger.debug(
                .transcription,
                "whisperkit_transcription_assembled",
                metadata: [
                    "windows": "\(results.count)",
                    "segments": "\(segments.count)",
                    "collapsed": "\(baseText != mergedFallbackText)",
                ]
            )
            let text = autoPunctuation
                ? baseText
                : Self.stripTrailingPunctuation(from: baseText)

            if text.isEmpty {
                return TranscriptionResult(
                    text: baseText,
                    segments: segments
                )
            }

            return TranscriptionResult(text: text, segments: segments)
        }

        activeTranscriptionTask = task
        defer { activeTranscriptionTask = nil }

        return try await task.value
    }

    func cancel() async {
        activeTranscriptionTask?.cancel()
        activeTranscriptionTask = nil
    }

    private func pipeline(for model: ModelChoice) async throws -> WhisperKit {
        if let pipeline, loadedModel == model {
            return pipeline
        }

        if let existingPipeline = pipeline {
            await existingPipeline.unloadModels()
            self.pipeline = nil
            loadedModel = nil
        }

        let modelDirectory = AppSettings.resolvedModelDirectory(for: model)
        guard AppSettings.isValidModelDirectory(modelDirectory) else {
            throw AppFailure.modelUnavailable(FailureDetails("Expected local model files at \(modelDirectory.path)."))
        }

        let config = WhisperKitConfig(
            modelFolder: modelDirectory.path,
            verbose: false,
            load: false,
            download: false
        )

        let pipeline = try await WhisperKit(config)
        self.pipeline = pipeline
        loadedModel = model
        return pipeline
    }

    private static func defaultDecodingOptions() -> DecodingOptions {
        DecodingOptions(
            task: .transcribe,
            temperature: 0.0,
            temperatureIncrementOnFallback: 0.2,
            temperatureFallbackCount: 5,
            usePrefillPrompt: false,
            usePrefillCache: false,
            skipSpecialTokens: true,
            withoutTimestamps: false,
            wordTimestamps: false,
            compressionRatioThreshold: 2.4,
            logProbThreshold: -1.0,
            firstTokenLogProbThreshold: -1.5,
            noSpeechThreshold: 0.6,
            concurrentWorkerCount: 4,
            chunkingStrategy: .vad
        )
    }

    private static func liveDecodingOptions() -> DecodingOptions {
        DecodingOptions(
            task: .transcribe,
            temperature: 0.0,
            temperatureIncrementOnFallback: 0.2,
            temperatureFallbackCount: 1,
            usePrefillPrompt: true,
            usePrefillCache: true,
            skipSpecialTokens: true,
            withoutTimestamps: false,
            wordTimestamps: false,
            compressionRatioThreshold: 2.4,
            logProbThreshold: -1.0,
            firstTokenLogProbThreshold: -1.5,
            noSpeechThreshold: 0.6,
            concurrentWorkerCount: 4,
            chunkingStrategy: .vad
        )
    }

    private static func normalizeWhitespace(_ text: String) -> String {
        text
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func assembledTranscriptText(
        windowTexts: [String],
        segmentTexts: [String],
        fallbackText: String
    ) -> String {
        let stitchedWindowText = mergeOverlappingTexts(windowTexts)
        let stitchedSegmentText = mergeOverlappingTexts(segmentTexts)
        let candidate = [
            stitchedWindowText,
            normalizeWhitespace(fallbackText),
            stitchedSegmentText,
        ].first(where: { !$0.isEmpty }) ?? ""
        return collapseRepeatedSentenceRuns(in: candidate)
    }

    static func mergeOverlappingTexts(_ texts: [String]) -> String {
        var mergedWords = [String]()
        var comparisonWords = [String]()

        for text in texts {
            let normalized = normalizeWhitespace(text)
            guard !normalized.isEmpty else { continue }

            let words = normalized.split(separator: " ").map(String.init)
            let candidateComparisonWords = words.map(normalizedComparisonToken)
            guard candidateComparisonWords.contains(where: { !$0.isEmpty }) else { continue }

            if mergedWords.isEmpty {
                mergedWords = words
                comparisonWords = candidateComparisonWords
                continue
            }

            let overlap = overlapWordCount(
                existing: comparisonWords,
                candidate: candidateComparisonWords
            )

            if overlap == candidateComparisonWords.count {
                continue
            }

            if overlap > 0 {
                mergedWords.append(contentsOf: words.dropFirst(overlap))
                comparisonWords.append(contentsOf: candidateComparisonWords.dropFirst(overlap))
            } else {
                mergedWords.append(contentsOf: words)
                comparisonWords.append(contentsOf: candidateComparisonWords)
            }
        }

        return normalizeWhitespace(mergedWords.joined(separator: " "))
    }

    static func deduplicatedSegments(_ segments: [TranscriptionSegment]) -> [TranscriptionSegment] {
        struct SegmentKey: Hashable {
            let startCentiseconds: Int
            let endCentiseconds: Int
            let normalizedText: String
        }

        var seen = Set<SegmentKey>()
        var deduplicated = [TranscriptionSegment]()

        for segment in segments {
            let normalizedText = normalizeWhitespace(segment.text).lowercased()
            guard !normalizedText.isEmpty else { continue }

            let key = SegmentKey(
                startCentiseconds: Int((segment.startTime * 100).rounded()),
                endCentiseconds: Int((segment.endTime * 100).rounded()),
                normalizedText: normalizedText
            )

            guard seen.insert(key).inserted else { continue }
            deduplicated.append(segment)
        }

        return deduplicated
    }

    static func collapseRepeatedSentenceRuns(in text: String) -> String {
        let normalized = normalizeWhitespace(text)
        guard !normalized.isEmpty else { return "" }

        let sentences = splitIntoSentences(normalized)
        guard sentences.count > 1 else { return normalized }

        var collapsed = [String]()
        var index = 0

        while index < sentences.count {
            let sentence = sentences[index]
            let comparisonKey = sentenceComparisonKey(sentence)
            var runLength = 1

            while index + runLength < sentences.count,
                sentenceComparisonKey(sentences[index + runLength]) == comparisonKey
            {
                runLength += 1
            }

            if shouldCollapseRepeatedSentence(sentence, runLength: runLength) {
                collapsed.append(sentence)
            } else {
                collapsed.append(contentsOf: sentences[index..<index + runLength])
            }

            index += runLength
        }

        return normalizeWhitespace(collapsed.joined(separator: " "))
    }

    private static func overlapWordCount(existing: [String], candidate: [String]) -> Int {
        let filteredExisting = existing.filter { !$0.isEmpty }
        let filteredCandidate = candidate.filter { !$0.isEmpty }
        let maxOverlap = min(filteredExisting.count, filteredCandidate.count)

        guard maxOverlap > 0 else { return 0 }

        for overlap in stride(from: maxOverlap, through: 1, by: -1) {
            if Array(filteredExisting.suffix(overlap)) == Array(filteredCandidate.prefix(overlap)) {
                return overlap
            }
        }

        return 0
    }

    private static func normalizedComparisonToken(_ token: String) -> String {
        token
            .trimmingCharacters(in: .punctuationCharacters)
            .lowercased()
    }

    private static func splitIntoSentences(_ text: String) -> [String] {
        var sentences = [String]()
        var buffer = ""

        for character in text {
            buffer.append(character)
            if ".!?".contains(character) {
                let sentence = normalizeWhitespace(buffer)
                if !sentence.isEmpty {
                    sentences.append(sentence)
                }
                buffer = ""
            }
        }

        let trailingSentence = normalizeWhitespace(buffer)
        if !trailingSentence.isEmpty {
            sentences.append(trailingSentence)
        }

        return sentences
    }

    private static func sentenceComparisonKey(_ sentence: String) -> String {
        normalizeWhitespace(sentence)
            .trimmingCharacters(in: .punctuationCharacters)
            .lowercased()
    }

    private static func shouldCollapseRepeatedSentence(_ sentence: String, runLength: Int) -> Bool {
        guard runLength > 1 else { return false }
        let words = normalizeWhitespace(sentence).split(separator: " ")
        return words.count >= 5
    }

    private static func stripTrailingPunctuation(from text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = result.last, " .!?".contains(last) {
            result.removeLast()
        }
        return result
    }
}
