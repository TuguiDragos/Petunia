import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var showMain = {}
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.activate()
        Task {   // sometimes macOS starts the app without its window
            try? await Task.sleep(for: .seconds(1))
            if !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) { showMain() }
        }
    }
    // Music keeps playing after the window closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }
}

@main struct PetuniaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var player = Player(engine: WebEngine(), preferences: Preferences())
    @State private var updates = Updates()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        let _ = delegate.showMain = { openWindow(id: "main") }
        Window("Petunia", id: "main") {
            StageView().environment(player).environment(updates)
                .task {
                    if player.engine?.page.url == nil { player.engine?.start() }
                    updates.start()
                }
        }
        .defaultSize(width: 1210, height: 788).restorationBehavior(.disabled).defaultLaunchBehavior(.presented)
        .commands { Menus(player: player, updates: updates) { openWindow(id: "main") } }
    }
}
