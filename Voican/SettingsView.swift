import AppKit
import SwiftUI

struct SettingsView: View {
    var store: AppStore

    var body: some View {
        Form {
            Section("General") {
                ShortcutRecorderRow(shortcut: store.settings.shortcut) { store.updateShortcut($0) }

                Toggle(
                    "Launch at login",
                    isOn: Binding(
                        get: { store.settings.launchAtLogin },
                        set: { store.updateLaunchAtLogin($0) }
                    )
                )
            }

            Section("Dictation") {
                Toggle(
                    "Auto punctuation",
                    isOn: Binding(
                        get: { store.settings.autoPunctuation },
                        set: { store.updateAutoPunctuation($0) }
                    )
                )

                Text(
                    "Controls a small trailing punctuation cleanup pass after transcription."
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                Button("Transcribe Audio File…") {
                    store.importAudioFile()
                }
                .disabled(!store.canImportAudioFile)

                Text(
                    "Imported files use the selected model and copy the transcript to the clipboard. No additional transcription model is downloaded."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section("Model") {
                Picker(
                    "Selected model",
                    selection: Binding(
                        get: { store.settings.selectedModel },
                        set: { store.updateSelectedModel($0) }
                    )
                ) {
                    ForEach(ModelChoice.allCases) { model in
                        if model.requiresDownload && !isOnDisk(model) {
                            Text("\(model.title) (not downloaded)").tag(model)
                                .disabled(true)
                        } else {
                            Text(model.title).tag(model)
                        }
                    }
                }

                Text(store.settings.selectedModel.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                liveModeModelNote

                LabeledContent("Warmup state", value: store.modelStatus.description)

                DisclosureGroup("Downloads and Warmup") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(modelsNotOnDisk) { model in
                            modelDownloadControls(for: model)
                        }

                        Text("Warm up only loads a local model into memory. It does not start a download.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Button("Warm Up Model Now") {
                            store.warmupModelNow()
                        }
                        .disabled(!canWarmUpModel)
                    }
                    .padding(.top, 4)
                }
            }

            Section("Insertion") {
                Picker(
                    "Insertion behaviour",
                    selection: Binding(
                        get: { store.settings.insertionMode },
                        set: { store.updateInsertionMode($0) }
                    )
                ) {
                    ForEach(InsertionMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                Toggle(
                    "Restore clipboard after paste",
                    isOn: Binding(
                        get: { store.settings.preserveClipboard },
                        set: { store.updatePreserveClipboard($0) }
                    )
                )

                LabeledContent(
                    "Accessibility",
                    value: permissionDescription(store.accessibilityPermissionStatus))

                Button("Open Accessibility Settings") {
                    store.requestOrOpenAccessibilityAccess(promptIfNeeded: true)
                }

                Text(
                    "Paste mode needs Accessibility permission so Voican can send Cmd+V to the foreground app."
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                DisclosureGroup("Troubleshooting") {
                    VStack(alignment: .leading, spacing: 10) {
                        Button("Refresh Accessibility Status") {
                            store.refreshPermissionStatuses()
                        }

                        Text(
                            "If paste still fails after granting permission, remove and re-add this exact app in macOS Accessibility settings:"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        Text(Bundle.main.bundlePath)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)

                        Text(
                            "When enabled, Voican restores whatever was on your clipboard before the paste. When disabled, the transcript remains on the clipboard after pasting."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.top, 4)
                }
            }

            Section("Advanced") {
                Toggle(
                    "Enable debug logging",
                    isOn: Binding(
                        get: { store.settings.debugLogging },
                        set: { store.updateDebugLogging($0) }
                    )
                )

                LabeledContent(
                    "Microphone", value: permissionDescription(store.microphonePermissionStatus))

                Button("Open Microphone Settings") {
                    store.openMicrophoneSettings()
                }

                DisclosureGroup("Logging Details") {
                    Text(
                        "Operational events are logged without transcript text unless debug logging is explicitly enabled."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                }
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .frame(width: 680)
    }

    private func permissionDescription(_ status: PermissionStatus) -> String {
        switch status {
        case .notDetermined:
            return "Not Determined"
        case .granted:
            return "Granted"
        case .denied:
            return "Denied"
        }
    }

    private func isOnDisk(_ model: ModelChoice) -> Bool {
        store.downloadStatus(for: model) == .downloaded
    }

    private var isDownloadRunning: Bool {
        ModelChoice.allCases.contains {
            if case .downloading = store.downloadStatus(for: $0) { return true }
            return false
        }
    }

    private var modelsNotOnDisk: [ModelChoice] {
        ModelChoice.allCases.filter { !isOnDisk($0) }
    }

    /// The model a dictation session would run on right now, when its files are on disk.
    private var sessionModelOnDisk: ModelChoice? {
        guard let model = store.settings.sessionModel(isAvailable: isOnDisk), isOnDisk(model) else {
            return nil
        }
        return model
    }

    private var canWarmUpModel: Bool {
        sessionModelOnDisk != nil
    }

    /// Live mode cannot run on Cohere Transcribe, so say which model it uses instead.
    @ViewBuilder
    private var liveModeModelNote: some View {
        if store.settings.insertionMode == .live, !store.settings.selectedModel.supportsLiveDictation {
            if let liveModel = sessionModelOnDisk {
                Text("Live mode streams through Whisper, so live sessions use \(liveModel.title).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text(
                    "Live mode streams through Whisper. Download a Whisper model under Downloads and Warmup to use it."
                )
                .font(.caption)
                .foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder
    private func modelDownloadControls(for model: ModelChoice) -> some View {
        let status = store.downloadStatus(for: model)

        VStack(alignment: .leading, spacing: 6) {
            if model == store.settings.selectedModel {
                Text("The selected model is not on this Mac yet. Download it once to enable local transcription.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            HStack {
                Text(model.title)
                    .font(.caption)
                Spacer()
                Text(status.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if case .downloading(let progress) = status {
                if let progress {
                    ProgressView(value: progress, total: 1)
                        .controlSize(.small)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }

                Button("Cancel Download") {
                    store.cancelModelDownload(model)
                }
            } else {
                Button("Download \(model.title)") {
                    store.downloadModel(model)
                }
                // One download runs at a time.
                .disabled(isDownloadRunning)
            }

            if let downloadNote = model.downloadNote {
                Text(downloadNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if case .failed(let message) = status {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }
}

private struct ShortcutRecorderRow: View {
    let shortcut: GlobalShortcut
    let onUpdate: (GlobalShortcut) -> Void

    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Global shortcut")
                Text("This uses toggle mode: press once to start, again to stop.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if isRecording {
                Button("Press new shortcut…") {
                    toggleRecording()
                }
                .buttonStyle(BorderedProminentButtonStyle())
            } else {
                Button(shortcut.displayString) {
                    toggleRecording()
                }
                .buttonStyle(BorderedButtonStyle())
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func toggleRecording() {
        isRecording ? stopRecording() : startRecording()
    }

    private func startRecording() {
        guard !isRecording else { return }
        isRecording = true

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stopRecording()
                return nil
            }

            if let shortcut = GlobalShortcut.capture(from: event) {
                onUpdate(shortcut)
                stopRecording()
                return nil
            }

            NSSound.beep()
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}
