import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MainView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var modeNS
    @ViewState private var isDropTargeted: Bool = false

    var body: some View {
        Group {
            if !store.isMainWindowVisible {
                // Shed heavy view hierarchy, Liquid Glass surfaces, and wallpaper textures when parked in Menu Bar
                Color.clear
            } else {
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
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .navigationTitle("")
                                .background(Color.clear)
                                .toolbar {
                                    ToolbarItem(placement: .navigation) {
                                        pageTitleCapsule
                                    }
                                    .sharedBackgroundVisibility(.hidden)

                                    ToolbarItem(placement: .principal) {
                                        modeGlassCapsule
                                    }
                                    .sharedBackgroundVisibility(.hidden)
                                }
                        }
                        .scrollContentBackground(.hidden)
                    }

                    if isDropTargeted {
                        yamlDropOverlay
                    }

                    if let msg = store.toastMessage {
                        toastOverlay(message: msg, isError: store.toastIsError)
                            .padding(20)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                    handleYamlDrop(providers)
                }
            }
        }
        .animation(.snappy(duration: 0.22), value: store.toastMessage)
        .tint(AccentPalette.color(for: store.settings.accent))
        .preferredColorScheme(AccentPalette.colorScheme(for: store.settings.appearance))
    }

    private func handleYamlDrop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            accepted = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url: URL? = {
                    if let data = item as? Data {
                        return URL(dataRepresentation: data, relativeTo: nil)
                    }
                    return item as? URL
                }()
                guard let url else { return }
                let ext = url.pathExtension.lowercased()
                Task { @MainActor in
                    if ext == "yaml" || ext == "yml" {
                        store.addFile(url.path)
                        store.selectedTab = .profiles
                    } else {
                        store.showToast("仅支持拖入 .yaml / .yml 配置文件", isError: true)
                    }
                }
            }
        }
        return accepted
    }

    private var yamlDropOverlay: some View {
        ZStack {
            Color.black.opacity(0.22).ignoresSafeArea()
            VStack(spacing: 10) {
                Image(systemName: "doc.badge.plus")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(AccentPalette.color(for: store.settings.accent))
                Text("松开以导入 Mihomo YAML 配置")
                    .font(GlazeType.cardTitle)
                    .foregroundStyle(GlassInk.primary(colorScheme))
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18))
        }
        .allowsHitTesting(false)
    }

    private func sidebar(selection: Binding<AppTab?>) -> some View {
        List(AppTab.allCases, selection: selection) { tab in
            Label {
                HStack {
                    Text(tab.title)
                        .font(GlazeType.sidebarItem)
                    Spacer()
                    if tab == .connections && store.telemetry.connection_count > 0 {
                        Text("\(store.telemetry.connection_count)")
                            .font(GlazeType.badge)
                            .monospacedDigit()
                            .foregroundStyle(GlassInk.secondary(colorScheme))
                    } else if tab == .rules && !store.rules.isEmpty {
                        Text("\(store.rules.count)")
                            .font(GlazeType.badge)
                            .monospacedDigit()
                            .foregroundStyle(GlassInk.muted(colorScheme))
                    }
                }
            } icon: {
                Image(systemName: tab.symbol)
                    .font(.system(size: 14, weight: .medium))
            }
            .padding(.vertical, 2)
            .tag(tab)
            .accessibilityIdentifier("nav-\(tab.rawValue)")
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 5) {
                Divider()
                HStack(spacing: 7) {
                    Circle()
                        .fill(
                            store.status.drift_alert != nil
                                ? Color.orange
                                : (store.status.isRunning ? Color.green : Color.secondary.opacity(0.45))
                        )
                        .frame(width: 8, height: 8)
                    Text("Mihomo Core")
                        .font(GlazeType.bodySemibold)
                        .foregroundStyle(GlassInk.primary(colorScheme))
                }
                Text(store.status.running_version ?? "内核已停止")
                    .font(GlazeType.secondary)
                    .foregroundStyle(GlassInk.secondary(colorScheme))
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var pageTitleCapsule: some View {
        HStack(spacing: 7) {
            Image(systemName: store.selectedTab.symbol)
                .font(GlazeType.toolbarLabel)
                .foregroundStyle(AccentPalette.color(for: store.settings.accent))
            Text(store.selectedTab.title)
                .font(GlazeType.toolbarLabel)
                .foregroundStyle(GlassInk.primary(colorScheme))
        }
        .padding(.horizontal, 15)
        .frame(height: 34)
        .glassEffect(.regular, in: .capsule)
        .accessibilityIdentifier("page-header-title")
    }

    @ViewBuilder
    private var modeGlassCapsule: some View {
        if store.status.exit_proxy_enabled {
            HStack(spacing: 7) {
                Circle().fill(Color.green).frame(width: 7, height: 7)
                Text("住宅 IP 出口已接管")
                    .font(GlazeType.toolbarLabel)
                    .foregroundStyle(GlassInk.primary(colorScheme))
            }
            .padding(.horizontal, 15)
            .frame(height: 34)
            .glassEffect(.regular, in: .capsule)
        } else {
            let modes: [(String, String)] = [("rule", "规则"), ("global", "全局"), ("direct", "直连")]
            HStack(spacing: 2) {
                ForEach(modes, id: \.0) { key, label in
                    let selected = store.settings.mode == key
                    Button {
                        store.setMode(key)
                    } label: {
                        Text(label)
                            .font(selected ? GlazeType.toolbarLabel : GlazeType.toolbarInactive)
                            .foregroundStyle(selected ? GlassInk.primary(colorScheme) : GlassInk.secondary(colorScheme))
                            .padding(.horizontal, 15)
                            .frame(height: 28)
                            .background {
                                if selected {
                                    Capsule()
                                        .fill(colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.10))
                                        .matchedGeometryEffect(id: "mode-pill", in: modeNS)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("mode-\(key)")
                }
            }
            .padding(.horizontal, 3)
            .frame(height: 34)
            .glassEffect(.regular.interactive(), in: .capsule)
            .animation(.snappy(duration: 0.2), value: store.settings.mode)
            .accessibilityIdentifier("mode-picker")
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
            Text("无法启动 Glaze")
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
                .font(GlazeType.bodyMedium)
                .lineLimit(2)
            Button {
                store.dismissToast()
            } label: {
                Image(systemName: "xmark")
                    .font(GlazeType.badge)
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
