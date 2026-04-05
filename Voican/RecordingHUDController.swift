import AppKit
import CoreGraphics
import SwiftUI

@MainActor
protocol RecordingHUDControlling {
    func present(store: AppStore)
    func dismiss()
}

@MainActor
protocol HUDDisplaySelecting {
    func displayFrameForHUD() -> NSRect?
}

@MainActor
struct FrontmostAppHUDDisplaySelector: HUDDisplaySelecting {
    struct ScreenFrame: Equatable {
        let frame: NSRect
        let visibleFrame: NSRect
        let isMain: Bool
    }

    private struct CandidateWindow {
        let bounds: NSRect
    }

    private let frontmostApplicationProvider: () -> NSRunningApplication?
    private let windowInfoProvider: () -> [[String: Any]]
    private let screenFramesProvider: () -> [ScreenFrame]

    init(
        frontmostApplicationProvider: @escaping () -> NSRunningApplication? = {
            NSWorkspace.shared.frontmostApplication
        },
        windowInfoProvider: @escaping () -> [[String: Any]] = {
            (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]) ?? []
        },
        screenFramesProvider: @escaping () -> [ScreenFrame] = {
            NSScreen.screens.map { screen in
                ScreenFrame(
                    frame: screen.frame,
                    visibleFrame: screen.visibleFrame,
                    isMain: screen == NSScreen.main
                )
            }
        }
    ) {
        self.frontmostApplicationProvider = frontmostApplicationProvider
        self.windowInfoProvider = windowInfoProvider
        self.screenFramesProvider = screenFramesProvider
    }

    func displayFrameForHUD() -> NSRect? {
        if let frontmostApp = frontmostApplicationProvider(),
            let matchedScreen = screenFrame(for: frontmostApp)
        {
            return matchedScreen.visibleFrame
        }

        let screenFrames = screenFramesProvider()
        return screenFrames.first(where: \.isMain)?.visibleFrame ?? screenFrames.first?.visibleFrame
    }

    private func screenFrame(for application: NSRunningApplication) -> ScreenFrame? {
        let screenFrames = screenFramesProvider()
        guard let mainScreenMaxY = screenFrames.first(where: \.isMain)?.frame.maxY else {
            return nil
        }
        let candidateWindows = windowInfoProvider()
            .compactMap {
                candidateWindow(
                    from: $0,
                    processIdentifier: application.processIdentifier,
                    mainScreenMaxY: mainScreenMaxY
                )
            }

        guard let dominantWindow = candidateWindows.max(by: { score(for: $0) < score(for: $1) }) else {
            return nil
        }

        return screenFrames.max { lhs, rhs in
            intersectionArea(between: lhs.visibleFrame, and: dominantWindow.bounds)
                < intersectionArea(between: rhs.visibleFrame, and: dominantWindow.bounds)
        }
    }

    private func candidateWindow(
        from info: [String: Any],
        processIdentifier: pid_t,
        mainScreenMaxY: CGFloat
    ) -> CandidateWindow? {
        guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
            ownerPID == processIdentifier,
            let bounds = info[kCGWindowBounds as String] as? [String: Any],
            let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary)
        else {
            return nil
        }

        let boundsRect = NSRect(
            x: rect.minX,
            y: mainScreenMaxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
        guard boundsRect.width >= 200, boundsRect.height >= 120 else {
            return nil
        }

        let layer = info[kCGWindowLayer as String] as? Int ?? 0
        guard layer == 0 else { return nil }

        return CandidateWindow(bounds: boundsRect)
    }

    private func score(for candidateWindow: CandidateWindow) -> CGFloat {
        candidateWindow.bounds.width * candidateWindow.bounds.height
    }

    private func intersectionArea(between lhs: NSRect, and rhs: NSRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        guard !intersection.isNull else { return 0 }
        return intersection.width * intersection.height
    }
}

@MainActor
final class RecordingHUDController: RecordingHUDControlling {
    private var panel: RecordingHUDPanel?
    private let displaySelector: any HUDDisplaySelecting

    init() {
        self.displaySelector = FrontmostAppHUDDisplaySelector()
    }

    init(displaySelector: any HUDDisplaySelecting) {
        self.displaySelector = displaySelector
    }

    // Exposed for tests so shell placement assertions do not rely on reflection.
    var currentPanelFrame: NSRect? { panel?.frame }
    // Exposed for tests so window-level policy is validated directly.
    var currentPanelLevel: NSWindow.Level? { panel?.level }

    func present(store: AppStore) {
        let panel = panel ?? makePanel(store: store)
        position(panel)
        panel.orderFrontRegardless()
    }

    func dismiss() {
        panel?.orderOut(nil)
    }

    private func makePanel(store: AppStore) -> RecordingHUDPanel {
        let panel = RecordingHUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 110),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [
            .canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle,
        ]
        panel.contentView = NSHostingView(rootView: RecordingHUDView(store: store))

        self.panel = panel
        return panel
    }

    private func position(_ panel: NSPanel) {
        guard let visibleFrame = displaySelector.displayFrameForHUD() else { return }

        let x = visibleFrame.maxX - 220 - 20
        let y = visibleFrame.maxY - 110 - 20
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

private final class RecordingHUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct RecordingHUDView: View {
    var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.phase.displayTitle)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))

                    Text(store.phase.displaySubtitle)
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button {
                    store.stopOrCancel(trigger: .menu)
                } label: {
                    Image(systemName: store.phase.actionSymbolName)
                        .font(.system(size: 8, weight: .bold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
                .clipShape(Circle())
                .disabled(!store.canStop)
            }

            AudioSpectrumView(
                levels: store.recordingMeterLevels, isActive: store.phase == .recording)
        }
        .padding(10)
        .frame(width: 220, height: 110)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.ultraThinMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
        )
    }

}

private struct AudioSpectrumView: View {
    let levels: [CGFloat]
    let isActive: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule(style: .continuous)
                    .fill(barGradient(for: levels[index]))
                    .frame(width: 5, height: barHeight(for: levels[index]))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36, alignment: .bottomLeading)
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.black.opacity(0.22))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
        .animation(.easeOut(duration: 0.12), value: levels)
        .opacity(isActive ? 1 : 0.55)
    }

    private func barHeight(for level: CGFloat) -> CGFloat {
        5 + max(level, 0.08) * 26
    }

    private func barGradient(for level: CGFloat) -> LinearGradient {
        let intensity = min(max(level, 0), 1)
        let topColor = Color(red: 1.0, green: 0.42 + intensity * 0.3, blue: 0.18)
        let bottomColor = Color(red: 1.0, green: 0.74 + intensity * 0.18, blue: 0.28)
        return LinearGradient(colors: [bottomColor, topColor], startPoint: .bottom, endPoint: .top)
    }
}
