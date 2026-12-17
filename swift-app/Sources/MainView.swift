import AppKit
import SwiftUI

struct MainView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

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
                    VStack(spacing: 0) {
                        pageHeader
                        detailContent
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .navigationTitle("")
                    .background(Color.clear)
                    .toolbar {
                        ToolbarItem(placement: .principal) {
                            modeSegmentedPicker
                        }
                        .sharedBackgroundVisibility(.hidden)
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

    private var pageHeader: some View {
        HStack(spacing: 10) {
            Text(store.selectedTab.title)
                .font(.title2.weight(.bold))
                .foregroundStyle(GlassInk.primary(colorScheme))
                .shadow(
                    color: colorScheme == .dark ? Color.black.opacity(0.35) : Color.white.opacity(0.45),
                    radius: 2,
                    y: 1
                )
                .accessibilityIdentifier("page-header-title")
            Spacer()
        }
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private var modeSegmentedPicker: some View {
        Picker(
            "路由模式",
            selection: Binding(
                get: { store.settings.mode },
                set: { store.setMode($0) }
            )
        ) {
            Text("规则").tag("rule").accessibilityIdentifier("mode-rule")
            Text("全局").tag("global").accessibilityIdentifier("mode-global")
            Text("直连").tag("direct").accessibilityIdentifier("mode-direct")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 210)
        .accessibilityIdentifier("mode-picker")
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
