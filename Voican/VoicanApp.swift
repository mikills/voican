import SwiftUI

@main
struct VoicanApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var runtime: AppRuntime

    init() {
        let runtime = AppRuntime()
        _runtime = State(initialValue: runtime)
        appDelegate.configure(settingsPresenter: runtime.settingsWindowController)
    }

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
