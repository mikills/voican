import AppKit
import SwiftUI

@MainActor
protocol RecordingHUDControlling {
    func present(store: AppStore)
    func dismiss()
}

@MainActor
final class RecordingHUDController: RecordingHUDControlling {
    private var panel: RecordingHUDPanel?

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
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [
            .canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle,
        ]
        panel.contentView = NSHostingView(rootView: RecordingHUDView(store: store))

        self.panel = panel
        return panel
    }

    private func position(_ panel: NSPanel) {
        let screen = activeScreen() ?? NSScreen.main
        guard let screen else { return }

        let visibleFrame = screen.visibleFrame
        let x = visibleFrame.maxX - 220 - 20
        let y = visibleFrame.maxY - 110 - 20
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func activeScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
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
