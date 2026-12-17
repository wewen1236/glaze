import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var store: AppStore?
    var reopenMainWindow: (() -> Void)?

    func applicationWillTerminate(_ notification: Notification) {
        store?.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            reopenMainWindow?()
        }
        return true
    }
}

struct VergeGlassApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ViewState private var store = AppStore()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Verge Glass", id: "main") {
            MainView()
                .environment(store)
                .frame(minWidth: 880, minHeight: 600)
                .onAppear {
                    delegate.store = store
                    delegate.reopenMainWindow = {
                        openWindow(id: "main")
                    }
                    store.applyDockPolicy(store.settings.dock_policy)
                }
        }
        .defaultSize(width: 1100, height: 740)

        MenuBarExtra {
            MenuBarPopoverView()
                .environment(store)
        } label: {
            MenuBarLabelView()
                .environment(store)
        }
        .menuBarExtraStyle(.window)
    }
}

@main
enum VergeGlassLauncher {
    static func main() {
        if CommandLine.arguments.contains("--self-test") {
            exit(AppStore.runSelfTestCLI())
        }
        VergeGlassApp.main()
    }
}
