import AppKit
import SwiftUI

struct MainView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var modeNS

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            AppBackgroundView()

            if let startupError = store.startupError {
                lockConflictView(startupError)
            } else {
                NavigationSplitView {
                    sidebar(selection: Binding(
                        get: { Optional(store.selectedTab) },
                        set: { if let tab = $0 { store.selectedTab = tab } }
                    ))
                    .navigationSplitViewColumnWidth(min: 196, ideal: 214, max: 240)
                } detail: {
                    detailContent
                        .navigationTitle("")
                        .background(Color.clear)
                        .toolbar {
                            ToolbarItem(placement: .navigation) {
                                pageTitleGlassCapsule
                            }
                            ToolbarItem(placement: .principal) {
                                modeGlassSwitcher
                            }
                        }
                }
                .scrollContentBackground(.hidden)
            }

            if let msg = store.toastMessage {
                toastOverlay(message: msg, isError: store.toastIsError)
                    .padding(20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.22), value: store.toastMessage)
        .tint(AccentPalette.color(for: store.settings.accent))
        .preferredColorScheme(AccentPalette.colorScheme(for: store.settings.appearance))
    }

    private func sidebar(selection: Binding<AppTab?>) -> some View {
        List(AppTab.allCases, selection: selection) { tab in
            Label {
                HStack {
                    Text(tab.title)
                    Spacer()
                    if tab == .connections && store.telemetry.connection_count > 0 {
                        Text("\(store.telemetry.connection_count)")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(GlassInk.secondary(colorScheme))
                    } else if tab == .rules && !store.rules.isEmpty {
                        Text("\(store.rules.count)")
                            .font(.caption2.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(GlassInk.muted(colorScheme))
                    }
                }
            } icon: {
                Image(systemName: tab.symbol)
            }
            .tag(tab)
            .accessibilityIdentifier("nav-\(tab.rawValue)")
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Divider()
                HStack(spacing: 6) {
                    Circle()
                        .fill(
                            store.status.drift_alert != nil
                                ? Color.orange
                                : (store.status.isRunning ? Color.green : Color.secondary.opacity(0.45))
                        )
                        .frame(width: 7, height: 7)
                    Text("Mihomo Core")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(GlassInk.primary(colorScheme))
                }
                Text(store.status.running_version ?? "内核已停止")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(GlassInk.secondary(colorScheme))
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var pageTitleGlassCapsule: some View {
        HStack(spacing: 6) {
            Image(systemName: store.selectedTab.symbol)
                .font(.callout.weight(.semibold))
                .foregroundStyle(AccentPalette.color(for: store.settings.accent))
            Text(store.selectedTab.title)
                .font(.callout.weight(.semibold))
                .foregroundStyle(GlassInk.primary(colorScheme))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .glassEffect(.regular, in: .capsule)
    }

    @ViewBuilder
    private var modeGlassSwitcher: some View {
        if store.status.residential_enabled {
            HStack(spacing: 6) {
                Circle().fill(Color.green).frame(width: 6, height: 6)
                Text("住宅出口接管")
                    .font(.caption.weight(.semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .glassEffect(.regular, in: .capsule)
        } else {
            let modes: [(String, String)] = [("rule", "规则"), ("global", "全局"), ("direct", "直连")]
            GlassEffectContainer(spacing: 4) {
                HStack(spacing: 2) {
                    ForEach(modes, id: \.0) { key, label in
                        let selected = store.settings.mode == key
                        Button {
                            store.setMode(key)
                        } label: {
                            Text(label)
                                .font(.callout.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? .primary : .secondary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 5)
                                .background {
                                    if selected {
                                        Capsule()
                                            .fill(Color.primary.opacity(0.12))
                                            .matchedGeometryEffect(id: "mode-pill", in: modeNS)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("mode-\(key)")
                    }
                }
                .padding(3)
                .glassEffect(.regular, in: .capsule)
            }
            .animation(.snappy(duration: 0.2), value: store.settings.mode)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch store.selectedTab {
        case .overview:
            OverviewView()
        case .nodes:
            NodesView()
        case .profiles:
            ProfilesView()
        case .rules:
            RulesView()
        case .connections:
            ConnectionsView()
        case .logs:
            LogsView()
        case .settings:
            SettingsView()
        }
    }

    private func lockConflictView(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 40))
                .foregroundStyle(.orange)
            Text("无法启动 Verge Glass")
                .font(.title2.bold())
            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Button("退出应用") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func toastOverlay(message: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? .red : .green)
            Text(message)
                .font(.callout)
                .lineLimit(2)
            Button {
                store.dismissToast()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .glassEffect(.regular, in: .capsule)
        .shadow(color: Color.black.opacity(0.14), radius: 10, y: 4)
    }
}
