import AppKit
import Carbon
import Foundation
import SwiftUI

enum TriggerSource: String {
    case menu
    case globalShortcut
}

enum InsertionMode: String, CaseIterable, Codable, Identifiable {
    case pasteIntoActiveApp
    case copyOnly
    case live

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pasteIntoActiveApp:
            return "Paste into Active App"
        case .copyOnly:
            return "Copy Only"
        case .live:
            return "Live"
        }
    }

    var description: String {
        switch self {
        case .pasteIntoActiveApp:
            return "Copy the transcript and send Cmd+V to the focused app."
        case .copyOnly:
            return "Leave the transcript on the clipboard without sending a paste event."
        case .live:
            return "Paste confirmed words into the starting app while you keep speaking. Adds a small confirmation lag so text never rewrites itself."
        }
    }
}

enum ModelChoice: String, CaseIterable, Codable, Identifiable {
    case cohereNano
    case whisperSmall
    case whisperLargeV3Turbo

    enum Engine: Equatable, Sendable {
        case cohere
        case whisperKit
    }

    /// Whisper models that can back live dictation, most accurate first.
    static let liveCapableModels: [ModelChoice] = [.whisperLargeV3Turbo, .whisperSmall]

    var id: String { rawValue }

    var engine: Engine {
        switch self {
        case .cohereNano:
            return .cohere
        case .whisperSmall, .whisperLargeV3Turbo:
            return .whisperKit
        }
    }

    /// Live dictation streams through WhisperKit. Cohere Transcribe only decodes finished recordings.
    var supportsLiveDictation: Bool {
        engine == .whisperKit
    }

    var title: String {
        switch self {
        case .cohereNano:
            return "Cohere Transcribe 2.0 Nano"
        case .whisperSmall:
            return "Whisper Small (216 MB)"
        case .whisperLargeV3Turbo:
            return "Whisper Large v3 Turbo (626 MB)"
        }
    }

    var subtitle: String {
        switch self {
        case .cohereNano:
            return
                "Bundled, works offline out of the box. Supports Arabic, Chinese, Dutch, English, French, German, Greek, Italian, Japanese, Korean, Polish, Portuguese, Spanish and Vietnamese."
        case .whisperSmall:
            return "Supports 99 languages and live mode. Downloaded on demand."
        case .whisperLargeV3Turbo:
            return "More accurate than Whisper Small, with 99 languages and live mode. Downloaded on demand."
        }
    }

    /// Folder under `Resources/models` that a packaged build may ship for this model.
    var bundledFolderName: String? {
        switch self {
        case .cohereNano, .whisperSmall:
            return localStorageFolderName
        case .whisperLargeV3Turbo:
            return nil
        }
    }

    /// Folder under the models directory. For Whisper models this is also the WhisperKit variant to download.
    var localStorageFolderName: String {
        switch self {
        case .cohereNano:
            return "cohere-transcribe-2.0-nano-q8"
        case .whisperSmall:
            return "openai_whisper-small_216MB"
        case .whisperLargeV3Turbo:
            return "openai_whisper-large-v3-v20240930_626MB"
        }
    }

    /// Files that must exist in a model folder before the engine can load it.
    /// Names ending in `.mlmodelc` are compiled Core ML bundles and must be directories.
    /// `Scripts/bundle-model.sh` fetches the Cohere names for packaged builds; keep them in step.
    var requiredFiles: [String] {
        switch engine {
        case .cohere:
            return [
                "cohere_encoder_v3.mlmodelc",
                "cohere_decoder_cache_external_v4.mlmodelc",
                "vocab.json",
            ]
        case .whisperKit:
            return [
                "AudioEncoder.mlmodelc",
                "MelSpectrogram.mlmodelc",
                "TextDecoder.mlmodelc",
                "config.json",
                "generation_config.json",
            ]
        }
    }

    /// Shown next to the download button while the model is not on disk.
    var downloadNote: String? {
        switch self {
        case .cohereNano:
            return "Packaged releases bundle this model. Local debug builds need this one-time download of about 530 MB."
        case .whisperSmall, .whisperLargeV3Turbo:
            return nil
        }
    }

    /// Packaged builds ship Cohere Nano. The Whisper models must be downloaded before they can be selected.
    var requiresDownload: Bool {
        self != .cohereNano
    }
}

enum PermissionStatus: Equatable {
    case notDetermined
    case granted
    case denied
}

enum RecoveryAction: Equatable {
    case openMicrophoneSettings
    case openAccessibilitySettings

    var title: String {
        switch self {
        case .openMicrophoneSettings:
            return "Open Microphone Settings"
        case .openAccessibilitySettings:
            return "Open Accessibility Settings"
        }
    }
}

struct ErrorDescriptor: Equatable {
    let title: String
    let message: String
    let recoverySuggestion: String
    let recoveryAction: RecoveryAction?
}

struct FailureDetails: Error, Equatable, Sendable {
    let message: String

    init(_ message: String) {
        self.message = message
    }
}

enum AudioCaptureFailure: Error, Equatable, Sendable {
    case targetFormatUnavailable
    case recordingAlreadyActive
    case unsupportedInputConversion
    case missingActiveRecording
    case conversionBufferAllocationFailed
    case conversionFailed
    case underlying(FailureDetails)

    var message: String {
        switch self {
        case .targetFormatUnavailable:
            return "Failed to create 16 kHz mono PCM audio format. This indicates a system-level audio issue."
        case .recordingAlreadyActive:
            return "A recording session is already active."
        case .unsupportedInputConversion:
            return "Unable to convert input audio into 16 kHz mono PCM."
        case .missingActiveRecording:
            return "No active recording exists."
        case .conversionBufferAllocationFailed:
            return "Failed to allocate conversion buffer."
        case .conversionFailed:
            return "Audio conversion failed."
        case .underlying(let details):
            return details.message
        }
    }
}

enum StateViolationFailure: Error, Equatable, Sendable {
    case invalidDictationTransition(phase: String, event: String)
    case statusItemButtonUnavailable

    var message: String {
        switch self {
        case .invalidDictationTransition(let phase, let event):
            return "Invalid transition from \(phase) using \(event)."
        case .statusItemButtonUnavailable:
            return "The menu bar status item button was unavailable during setup."
        }
    }
}

enum AppFailure: Error, Equatable, Sendable {
    case microphoneDenied
    case accessibilityDenied
    case audioCaptureFailed(AudioCaptureFailure)
    case modelUnavailable(FailureDetails)
    case liveModelUnavailable
    case transcriptionFailed(FailureDetails)
    case recordingTooShort
    case insertionFailed(FailureDetails)
    case launchAtLoginFailed(FailureDetails)
    case invalidShortcut
    case modelDownloadFailed(FailureDetails)
    case settingsPersistenceFailed(FailureDetails)
    case shellSetupFailed(FailureDetails)
    case stateViolation(StateViolationFailure)
}

enum ModelStatus: Equatable {
    case idle
    case warmingUp
    case ready
    case failed(String)

    var description: String {
        switch self {
        case .idle:
            return "Idle"
        case .warmingUp:
            return "Warming up"
        case .ready:
            return "Ready"
        case .failed(let message):
            return "Failed: \(message)"
        }
    }
}

enum DictationPhase: Equatable {
    case idle
    case recording
    case processing
    case inserting
    case success
    case error(ErrorDescriptor)

    var displayTitle: String {
        switch self {
        case .idle: return "Idle"
        case .recording: return "Recording"
        case .processing: return "Processing"
        case .inserting: return "Inserting"
        case .success: return "Done"
        case .error: return "Error"
        }
    }

    var displaySubtitle: String {
        switch self {
        case .idle: return "Ready to dictate"
        case .recording: return "Listening…"
        case .processing: return "Transcribing…"
        case .inserting: return "Pasting…"
        case .success: return "Transcript delivered"
        case .error: return "Something went wrong"
        }
    }

    var symbolName: String {
        switch self {
        case .idle: return "circle"
        case .recording: return "record.circle.fill"
        case .processing: return "hourglass.circle.fill"
        case .inserting: return "arrow.down.doc.fill"
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.circle.fill"
        }
    }

    var actionSymbolName: String {
        switch self {
        case .recording: return "stop.fill"
        case .processing, .inserting: return "xmark"
        case .idle, .success, .error: return "mic.fill"
        }
    }

    var canStartDictation: Bool {
        switch self {
        case .idle, .success, .error: return true
        case .recording, .processing, .inserting: return false
        }
    }

    var canStopDictation: Bool {
        switch self {
        case .recording, .processing, .inserting: return true
        case .idle, .success, .error: return false
        }
    }

    var displayColor: Color {
        switch self {
        case .recording: return .red
        case .processing, .inserting: return .orange
        case .success: return .green
        case .error: return .yellow
        case .idle: return .secondary
        }
    }
}

struct TranscriptionSegment: Codable, Equatable, Sendable {
    let startTime: TimeInterval
    let endTime: TimeInterval
    let text: String
}

struct TranscriptionResult: Codable, Equatable, Sendable {
    let text: String
    let segments: [TranscriptionSegment]

    private static let previewMaxLength = 96

    var preview: String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > Self.previewMaxLength else { return trimmed }
        return String(trimmed.prefix(Self.previewMaxLength - 1)) + "…"
    }
}

struct GlobalShortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiersRawValue: UInt

    init(keyCode: UInt32, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.modifiersRawValue = modifiers.intersection(Self.allowedModifierMask).rawValue
    }

    static let `default` = GlobalShortcut(keyCode: 49, modifiers: [.control, .option])

    private static let allowedModifierMask: NSEvent.ModifierFlags = [
        .command, .option, .control, .shift,
    ]

    var modifiers: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifiersRawValue).intersection(Self.allowedModifierMask)
    }

    var carbonModifiers: UInt32 {
        var flags: UInt32 = 0
        if modifiers.contains(.command) { flags |= UInt32(cmdKey) }
        if modifiers.contains(.option) { flags |= UInt32(optionKey) }
        if modifiers.contains(.control) { flags |= UInt32(controlKey) }
        if modifiers.contains(.shift) { flags |= UInt32(shiftKey) }
        return flags
    }

    var displayString: String {
        let components = modifierSymbols + [Self.keyName(for: keyCode)]
        return components.joined()
    }

    static func capture(from event: NSEvent) -> GlobalShortcut? {
        let modifiers = event.modifierFlags.intersection(allowedModifierMask)
        guard !modifiers.isEmpty else { return nil }
        return GlobalShortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers)
    }

    private var modifierSymbols: [String] {
        var values: [String] = []
        if modifiers.contains(.control) { values.append("⌃") }
        if modifiers.contains(.option) { values.append("⌥") }
        if modifiers.contains(.shift) { values.append("⇧") }
        if modifiers.contains(.command) { values.append("⌘") }
        return values
    }

    private static func keyName(for keyCode: UInt32) -> String {
        switch keyCode {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 22: return "6"
        case 23: return "5"
        case 24: return "="
        case 25: return "9"
        case 26: return "7"
        case 27: return "-"
        case 28: return "8"
        case 29: return "0"
        case 30: return "]"
        case 31: return "O"
        case 32: return "U"
        case 33: return "["
        case 34: return "I"
        case 35: return "P"
        case 37: return "L"
        case 38: return "J"
        case 39: return "'"
        case 40: return "K"
        case 41: return ";"
        case 42: return "\\"
        case 43: return ","
        case 44: return "/"
        case 45: return "N"
        case 46: return "M"
        case 47: return "."
        case 49: return "Space"
        case 50: return "`"
        case 53: return "Esc"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        case 36: return "↩"
        case 48: return "⇥"
        case 51: return "⌫"
        case 76: return "⌤"
        case 117: return "⌦"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default:
            return "Key \(keyCode)"
        }
    }
}

enum AppErrorMapper {
    static func map(_ failure: AppFailure) -> ErrorDescriptor {
        switch failure {
        case .microphoneDenied:
            return ErrorDescriptor(
                title: "Microphone Access Required",
                message: "Voican cannot start recording because microphone access is denied.",
                recoverySuggestion:
                    "Open System Settings and allow microphone access for Voican, then try again.",
                recoveryAction: .openMicrophoneSettings
            )
        case .accessibilityDenied:
            return ErrorDescriptor(
                title: "Transcript Copied to Clipboard",
                message:
                    "Voican copied your transcript, but it could not paste into the focused app because Accessibility access is not enabled.",
                recoverySuggestion:
                    "Paste manually now, or enable Accessibility access so Voican can send Cmd+V to the active app. If Voican already appears in Accessibility but paste still fails after a rebuild, remove it and re-add \(Bundle.main.bundlePath).",
                recoveryAction: .openAccessibilitySettings
            )
        case .audioCaptureFailed(let failure):
            return ErrorDescriptor(
                title: "Recording Failed",
                message: "Audio capture stopped unexpectedly.",
                recoverySuggestion: failure.message,
                recoveryAction: nil
            )
        case .modelUnavailable(let details):
            return ErrorDescriptor(
                title: "Model Unavailable",
                message: "Voican could not find a usable local transcription model.",
                recoverySuggestion:
                    "\(details.message) Open Settings and download the selected model. Packaged builds bundle Cohere Transcribe 2.0 Nano, but local debug builds may need a one-time model download. If this is a packaged build, reinstall the app to restore the bundled model.",
                recoveryAction: nil
            )
        case .liveModelUnavailable:
            return ErrorDescriptor(
                title: "Live Mode Needs a Whisper Model",
                message: "Live dictation streams through Whisper, and no Whisper model is downloaded.",
                recoverySuggestion:
                    "Open Settings and download Whisper Small or Whisper Large v3 Turbo, or switch the insertion behaviour to paste or copy.",
                recoveryAction: nil
            )
        case .transcriptionFailed(let details):
            return ErrorDescriptor(
                title: "Transcription Failed",
                message: "Local inference did not produce a final transcript.",
                recoverySuggestion: details.message,
                recoveryAction: nil
            )
        case .insertionFailed(let details):
            return ErrorDescriptor(
                title: "Insertion Failed",
                message: "Voican could not place the transcript into the active app.",
                recoverySuggestion: details.message,
                recoveryAction: nil
            )
        case .launchAtLoginFailed(let details):
            return ErrorDescriptor(
                title: "Launch at Login Failed",
                message: "Voican could not update the launch-at-login setting.",
                recoverySuggestion: details.message,
                recoveryAction: nil
            )
        case .invalidShortcut:
            return ErrorDescriptor(
                title: "Shortcut Registration Failed",
                message: "The selected global shortcut could not be registered.",
                recoverySuggestion: "Choose a different shortcut with at least one modifier key.",
                recoveryAction: nil
            )
        case .settingsPersistenceFailed(let details):
            return ErrorDescriptor(
                title: "Settings Save Failed",
                message: "Voican could not persist the new settings.",
                recoverySuggestion: details.message,
                recoveryAction: nil
            )
        case .shellSetupFailed(let details):
            return ErrorDescriptor(
                title: "App Shell Setup Failed",
                message: "Voican could not finish configuring its app shell.",
                recoverySuggestion: details.message,
                recoveryAction: nil
            )
        case .recordingTooShort:
            return ErrorDescriptor(
                title: "Nothing Captured",
                message: "The recording was too short to transcribe.",
                recoverySuggestion: "Hold the shortcut while speaking, then release to stop.",
                recoveryAction: nil
            )
        case .modelDownloadFailed(let details):
            return ErrorDescriptor(
                title: "Model Download Failed",
                message: "Voican could not download the requested model.",
                recoverySuggestion: details.message,
                recoveryAction: nil
            )
        case .stateViolation(let failure):
            return ErrorDescriptor(
                title: "Unexpected App State",
                message: "Voican hit a state transition that should not happen.",
                recoverySuggestion: failure.message,
                recoveryAction: nil
            )
        }
    }
}
