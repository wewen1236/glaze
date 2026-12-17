import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct OverviewView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    private var activePort: UInt16 {
        store.status.active_port ?? store.settings.port
    }

    private var endpoint: String {
        "127.0.0.1:\(activePort)"
    }

    private var shellExportCommand: String {
        "export https_proxy=http://127.0.0.1:\(activePort) http_proxy=http://127.0.0.1:\(activePort) all_proxy=socks5://127.0.0.1:\(activePort)"
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 14) {
                    if let drift = store.status.drift_alert {
                        driftBanner(drift)
                    }
                    if store.settings.profiles.isEmpty {
                        quickStartBanner
                    }
                    statusBarCard
                    kpiStrip
                    TrafficCanvasView(
                        samples: store.trafficHistory,
                        isRunning: store.status.isRunning,
                        isWindowVisible: store.isMainWindowVisible && store.selectedTab == .overview,
                        accentColor: AccentPalette.color(for: store.settings.accent)
                    )
                    .opaqueCard()
                    .frame(minHeight: 230, maxHeight: .infinity)
                    quickControlsRow
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 20)
                .frame(minHeight: geo.size.height, alignment: .top)
            }
        }
    }

    private var quickStartBanner: some View {
        HStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.title2)
                .foregroundStyle(AccentPalette.color(for: store.settings.accent))
            VStack(alignment: .leading, spacing: 3) {
                Text("快速开始使用 Verge Glass")
                    .font(.headline)
                    .foregroundStyle(GlassInk.primary(colorScheme))
                Text("直接拖拽 .yaml / .yml 文件到此窗口，或一键导入本地配置 / 剪贴板 HTTPS 订阅链接。")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(GlassInk.secondary(colorScheme))
            }
            Spacer()
            Button("导入 YAML") {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [
                    UTType(filenameExtension: "yaml") ?? .plainText,
                    UTType(filenameExtension: "yml") ?? .plainText,
                ]
                panel.allowsMultipleSelection = false
                if panel.runModal() == .OK, let url = panel.url {
                    store.addFile(url.path)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            Button("粘贴订阅") {
                if let clip = NSPasteboard.general.string(forType: .string)?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                   clip.hasPrefix("https://")
                {
                    let host = URL(string: clip)?.host ?? "订阅配置"
                    store.addSubscription(name: host, url: clip)
                } else {
                    store.selectedTab = .profiles
                    store.showToast("剪贴板未检测到 https:// 订阅链接，请在配置页手动添加", isError: false)
                }
            }
            .controlSize(.small)
        }
        .opaqueCard(padding: 14, highlight: AccentPalette.color(for: store.settings.accent))
    }

    private func driftBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.callout.weight(.medium))
            Spacer()
            if store.status.isRunning && store.status.system_proxy {
                Button("重新应用系统代理") {
                    store.setSystemProxy(true)
                }
                .controlSize(.small)
            }
        }
        .opaqueCard(padding: 12, highlight: .orange)
    }

    private var statusBarCard: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(store.status.isRunning ? Color.green : Color.secondary.opacity(0.45))
                        .frame(width: 9, height: 9)
                    Text(
                        store.isSwitching
                            ? "正在切换代理状态…"
                            : (store.status.isRunning ? "代理运行中" : "代理已停止")
                    )
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(GlassInk.primary(colorScheme))
                    .accessibilityIdentifier("proxy-status-title")

                    if let ver = store.status.running_version {
                        SemanticBadge(text: ver, tint: .green)
                    }
                    if let active = store.status.active_port, active != store.settings.port {
                        SemanticBadge(text: "\(store.settings.port) 已占用，已切换", tint: .orange)
                    }
                }
                HStack(spacing: 8) {
                    Text(store.settings.activeProfile?.name ?? "尚未选择配置")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(GlassInk.secondary(colorScheme))
                    Text("·").foregroundStyle(GlassInk.muted(colorScheme))
                    Text(endpoint)
                        .font(.callout.monospaced().weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(GlassInk.secondary(colorScheme))
                        .accessibilityIdentifier("proxy-endpoint-label")
                    Button("复制") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(endpoint, forType: .string)
                        store.showToast("已复制 \(endpoint)", isError: false)
                    }
                    .controlSize(.small)
                }
            }
            Spacer()
            if !store.status.isRunning && store.settings.activeProfile == nil {
                Button("前往配置") {
                    store.selectedTab = .profiles
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else {
                Button {
                    store.toggleProxy()
                } label: {
                    HStack(spacing: 6) {
                        if store.isSwitching {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: store.status.isRunning ? "stop.fill" : "play.fill")
                        }
                        Text(store.status.isRunning ? "停止代理" : "启动代理")
                            .fontWeight(.semibold)
                    }
                    .frame(minWidth: 96)
                }
                .buttonStyle(.borderedProminent)
                .tint(store.status.isRunning ? .red : AccentPalette.color(for: store.settings.accent))
                .controlSize(.large)
                .disabled(store.isSwitching)
                .accessibilityIdentifier("proxy-toggle-button")
            }
        }
        .opaqueCard(highlight: store.status.isRunning ? .green : nil)
    }

    private var kpiStrip: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4),
            spacing: 12
        ) {
            kpiCard(
                title: "下载速率",
                value: formatRate(store.telemetry.down_rate),
                sub: "累计 \(formatBytes(store.telemetry.download))",
                dot: .green
            )
            kpiCard(
                title: "上传速率",
                value: formatRate(store.telemetry.up_rate),
                sub: "累计 \(formatBytes(store.telemetry.upload))",
                dot: .blue
            )
            kpiCard(
                title: "活动连接",
                value: "\(store.telemetry.connection_count)",
                sub: store.status.isRunning ? "当前实时会话" : "内核未运行",
                dot: nil
            )
            kpiCard(
                title: "当前出口",
                value: activeNodeSummary,
                sub: "模式 · \(modeLabel)",
                dot: store.status.isRunning ? .teal : nil
            )
        }
    }

    private var activeNodeSummary: String {
        if store.settings.mode == "direct" {
            return "DIRECT"
        }
        if let group = store.primarySelectorGroup, !group.proxy.now.isEmpty {
            return group.proxy.now
        }
        return store.status.isRunning ? "运行中" : "未连接"
    }

    private var modeLabel: String {
        switch store.settings.mode {
        case "global": return "全局"
        case "direct": return "直连"
        default: return "规则"
        }
    }

    private func kpiCard(title: String, value: String, sub: String, dot: Color?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if let dot {
                    Circle().fill(dot).frame(width: 6, height: 6)
                }
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(GlassInk.secondary(colorScheme))
            }
            Text(value)
                .font(.title3.weight(.bold))
                .foregroundStyle(GlassInk.primary(colorScheme))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(sub)
                .font(.caption2.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(GlassInk.muted(colorScheme))
                .lineLimit(1)
        }
        .opaqueCard(padding: 14)
    }

    /// Strictly equal-height bottom quick controls using GridRow + matched vertical expansion.
    private var quickControlsRow: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                systemProxyCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                localProxyCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var systemProxyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("系统代理", systemImage: "globe")
                    .font(.headline)
                if store.status.system_proxy {
                    SemanticBadge(text: "已开启", tint: .green)
                }
                Spacer()
                Toggle(
                    "",
                    isOn: Binding(
                        get: { store.status.system_proxy },
                        set: { store.setSystemProxy($0) }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(!store.status.isRunning && !store.status.system_proxy)
                .accessibilityIdentifier("system-proxy-toggle")
            }
            HStack(spacing: 8) {
                Text("网络服务")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(GlassInk.secondary(colorScheme))
                Picker(
                    "",
                    selection: Binding(
                        get: { store.settings.service },
                        set: { store.setService($0) }
                    )
                ) {
                    let list = store.status.services.isEmpty
                        ? [store.settings.service]
                        : store.status.services
                    ForEach(list, id: \.self) { svc in
                        Text(svc).tag(svc)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 150)
                .disabled(store.status.system_proxy)
                Spacer()
                if !store.status.isRunning {
                    Text("启动代理后可开启")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(GlassInk.muted(colorScheme))
                }
            }
            .frame(minHeight: 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opaqueCard(highlight: store.status.system_proxy ? .green : nil)
    }

    private var localProxyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("终端代理", systemImage: "terminal")
                    .font(.headline)
                    .foregroundStyle(GlassInk.primary(colorScheme))
                SemanticBadge(
                    text: "Mixed :\(activePort)",
                    tint: store.status.isRunning ? AccentPalette.color(for: store.settings.accent) : .secondary
                )
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(shellExportCommand, forType: .string)
                    store.showToast("已复制终端代理环境变量命令", isError: false)
                } label: {
                    Label("复制命令", systemImage: "doc.on.doc")
                }
                .controlSize(.small)
                .accessibilityIdentifier("copy-shell-proxy-button")
            }
            HStack(spacing: 8) {
                Text("export http_proxy=http://\(endpoint) …")
                    .font(.caption.monospaced().weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(GlassInk.secondary(colorScheme))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                Text("HTTP / SOCKS5")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(GlassInk.muted(colorScheme))
            }
            .frame(minHeight: 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opaqueCard()
    }
}
