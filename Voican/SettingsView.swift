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
                    "Imported files use the selected Whisper model and copy the transcript to the clipboard. No additional transcription model is downloaded."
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
                        if model.requiresDownload && store.largeModelDownloadStatus != .downloaded {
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

                LabeledContent("Warmup state", value: store.modelStatus.description)

                DisclosureGroup("Downloads and Warmup") {
                    VStack(alignment: .leading, spacing: 10) {
                        switch store.settings.selectedModel {
                        case .whisperSmall:
                            if store.smallModelDownloadStatus != .downloaded {
                                Text(
                                    "This build does not currently include the bundled Whisper Small model. Download it once below to enable local transcription."
                                )
                                .font(.caption)
                                .foregroundStyle(.orange)

                                modelDownloadControls(
                                    title: "Whisper Small",
                                    status: store.smallModelDownloadStatus,
                                    downloadTitle: "Download Whisper Small",
                                    onDownload: store.downloadSmallModel,
                                    onCancel: store.cancelSmallModelDownload,
                                    helpText:
                                        "Packaged releases bundle this model. Local debug builds may need this one-time download."
                                )
                            }
                        case .whisperLargeV3Turbo:
                            if store.largeModelDownloadStatus != .downloaded {
                                modelDownloadControls(
                                    title: "Whisper Large v3 (626 MB)",
                                    status: store.largeModelDownloadStatus,
                                    downloadTitle: "Download Large Model",
                                    onDownload: store.downloadLargeModel,
                                    onCancel: store.cancelLargeModelDownload
                                )
                            }
                        }

                        Text("Warm up only loads the selected local model into memory. It does not start a download.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Button("Warm Up Model Now") {
                            store.warmupModelNow()
                        }
                        .disabled(!store.isModelAvailable(store.settings.selectedModel))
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

    @ViewBuilder
    private func modelDownloadControls(
        title: String,
        status: ModelDownloadStatus,
        downloadTitle: String,
        onDownload: @escaping () -> Void,
        onCancel: @escaping () -> Void,
        helpText: String? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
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
                    onCancel()
                }
            } else {
                Button(downloadTitle) {
                    onDownload()
                }
            }

            if let helpText {
                Text(helpText)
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
