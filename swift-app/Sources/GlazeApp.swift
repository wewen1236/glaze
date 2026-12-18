import AppKit
import Darwin
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var store: AppStore?
    var reopenMainWindow: (() -> Void)?
    weak var mainWindow: NSWindow?
    private var observers: [NSObjectProtocol] = []
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        installTerminationSignalHandlers()
    }

    /// Ensures SIGTERM/SIGINT tear down the Rust engine (killing child mihomo & restoring system proxy)
    /// rather than leaving orphaned mihomo processes behind.
    private func installTerminationSignalHandlers() {
        guard signalSources.isEmpty else { return }
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    self?.detachObservers()
                    self?.store?.shutdown()
                    Darwin.exit(0)
                }
            }
            src.resume()
            signalSources.append(src)
        }
    }

    func attachMainWindow(_ window: NSWindow) {
        guard mainWindow !== window else { return }
        detachObservers()
        mainWindow = window
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.store?.setWindowVisible(false) }
        })
        observers.append(nc.addObserver(forName: NSWindow.didMiniaturizeNotification, object: window, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.store?.setWindowVisible(false) }
        })
        observers.append(nc.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: window, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.store?.setWindowVisible(true) }
        })
        observers.append(nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.store?.setWindowVisible(true) }
        })
        observers.append(nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self, weak window] _ in
            guard let win = window else { return }
            let visible = win.isVisible && win.occlusionState.contains(.visible)
            Task { @MainActor in self?.store?.setWindowVisible(visible) }
        })
    }

    private func detachObservers() {
        for obs in observers {
            NotificationCenter.default.removeObserver(obs)
        }
        observers.removeAll()
    }

    func applicationWillTerminate(_ notification: Notification) {
        detachObservers()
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

/// Captures the exact AppKit NSWindow backing the SwiftUI main scene (immune to `.navigationTitle("")`).
struct MainWindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let win = view.window {
                onWindow(win)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let win = nsView.window {
                onWindow(win)
            }
        }
    }
}

struct GlazeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ViewState private var store = AppStore()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Glaze", id: "main") {
            MainView()
                .environment(store)
                .frame(minWidth: 880, minHeight: 600)
                .background(
                    MainWindowAccessor { win in
                        delegate.store = store
                        delegate.attachMainWindow(win)
                    }
                )
                .onAppear {
                    delegate.store = store
                    delegate.reopenMainWindow = {
                        store.setWindowVisible(true)
                        openWindow(id: "main")
                    }
                    store.setWindowVisible(true)
                    store.applyDockPolicy(store.settings.dock_policy)
                }
        }
        .defaultSize(width: 1100, height: 740)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("偏好设置…") {
                    store.setWindowVisible(true)
                    openWindow(id: "main")
                    store.selectedTab = .settings
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandMenu("代理控制") {
                Button(store.status.isRunning ? "停止代理" : "启动代理") {
                    store.toggleProxy()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(store.isSwitching || (!store.status.isRunning && store.settings.activeProfile == nil))

                Button(store.status.system_proxy ? "关闭系统代理" : "开启系统代理") {
                    store.setSystemProxy(!store.status.system_proxy)
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!store.status.isRunning && !store.status.system_proxy)

                Divider()

                Button("规则模式") { store.setMode("rule") }
                Button("全局模式") { store.setMode("global") }
                Button("直连模式") { store.setMode("direct") }
            }
            CommandMenu("导航") {
                ForEach(Array(AppTab.allCases.enumerated()), id: \.element.id) { idx, tab in
                    Button(tab.title) {
                        store.setWindowVisible(true)
                        openWindow(id: "main")
                        store.selectedTab = tab
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(idx + 1)")), modifiers: .command)
                }
            }
        }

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
enum GlazeLauncher {
    static func main() {
        if CommandLine.arguments.contains("--self-test") {
            exit(AppStore.runSelfTestCLI())
        }
        GlazeApp.main()
    }
}
