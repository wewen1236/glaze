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

    private var isLiveVisible: Bool {
        store.isMainWindowVisible && store.selectedTab == .overview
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
                        totalDownload: store.telemetry.download,
                        totalUpload: store.telemetry.upload,
                        isRunning: store.status.isRunning,
                        isWindowVisible: isLiveVisible
                    )
                    .opaqueCard()
                    .frame(minHeight: 240, maxHeight: .infinity)
                    quickControlsRow
                }
                .padding(20)
                .frame(minHeight: geo.size.height, alignment: .top)
            }
        }
    }

    private var quickStartBanner: some View {
        HStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(AccentPalette.color(for: store.settings.accent))
            VStack(alignment: .leading, spacing: 4) {
                Text("快速开始使用 Glaze")
                    .font(GlazeType.cardTitle)
                    .foregroundStyle(GlassInk.primary(colorScheme))
                Text("直接拖拽 .yaml / .yml 文件到此窗口，或一键导入本地配置 / 剪贴板 HTTPS 订阅链接。")
                    .font(GlazeType.secondary)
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
        }
        .opaqueCard(padding: 16, highlight: AccentPalette.color(for: store.settings.accent))
    }

    private func driftBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(GlazeType.bodyMedium)
            Spacer()
            if store.status.isRunning && store.status.system_proxy {
                Button("重新应用系统代理") {
                    store.setSystemProxy(true)
                }
                .controlSize(.small)
            }
        }
        .opaqueCard(padding: 14, highlight: .orange)
    }

    private var statusBarCard: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 9) {
                    Circle()
                        .fill(store.status.isRunning ? Color.green : Color.secondary.opacity(0.45))
                        .frame(width: 9, height: 9)
                    Text(
                        store.isSwitching
                            ? "正在切换代理状态…"
                            : (store.status.isRunning ? "代理运行中" : "代理已停止")
                    )
                    .font(GlazeType.statusTitle)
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
                    Text(
                        store.status.exit_proxy_enabled
                            ? (store.status.exit_proxy_name ?? "住宅 IP 出口")
                            : (store.settings.activeProfile?.name ?? "尚未选择配置")
                    )
                    .font(GlazeType.bodyMedium)
                    .foregroundStyle(GlassInk.secondary(colorScheme))
                    Text("·").foregroundStyle(GlassInk.muted(colorScheme))
                    Text(endpoint)
                        .font(GlazeType.mono)
                        .monospacedDigit()
                        .foregroundStyle(GlassInk.secondary(colorScheme))
                        .accessibilityIdentifier("proxy-endpoint-label")
                    Button("复制地址") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(endpoint, forType: .string)
                        store.showToast("已复制 \(endpoint)", isError: false)
                    }
                    .controlSize(.small)
                    Button("终端命令") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(shellExportCommand, forType: .string)
                        store.showToast("已复制终端代理环境变量命令", isError: false)
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("copy-shell-proxy-button")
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
                            .font(GlazeType.bodySemibold)
                    }
                    .frame(minWidth: 100)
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
        let downColor = GlazeChartPalette.download(colorScheme)
        let upColor = GlazeChartPalette.upload(colorScheme)
        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4),
            spacing: 12
        ) {
            smoothRateKpiCard(
                title: "下载速率",
                rate: store.telemetry.down_rate,
                sub: "累计 \(formatBytes(store.telemetry.download))",
                dot: downColor
            )
            smoothRateKpiCard(
                title: "上传速率",
                rate: store.telemetry.up_rate,
                sub: "累计 \(formatBytes(store.telemetry.upload))",
                dot: upColor
            )
            numericKpiCard(
                title: "活动连接",
                count: store.telemetry.connection_count,
                sub: store.status.isRunning ? "当前实时会话" : "内核未运行",
                dot: nil
            )
            textKpiCard(
                title: "当前出口",
                value: activeNodeSummary,
                sub: store.status.exit_proxy_enabled ? "住宅 IP 接管" : "模式 · \(modeLabel)",
                dot: store.status.isRunning ? upColor : nil
            )
        }
    }

    private var activeNodeSummary: String {
        if store.status.exit_proxy_enabled {
            return store.status.exit_proxy_name ?? "住宅 IP 出口"
        }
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

    private func smoothRateKpiCard(title: String, rate: UInt64, sub: String, dot: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(dot).frame(width: 7, height: 7)
                Text(title)
                    .font(GlazeType.secondary)
                    .foregroundStyle(GlassInk.secondary(colorScheme))
            }
            SmoothRateText(
                targetBytesPerSec: rate,
                isActive: isLiveVisible,
                font: GlazeType.heroMetric,
                color: GlassInk.primary(colorScheme)
            )
            Text(sub)
                .font(GlazeType.secondary)
                .monospacedDigit()
                .foregroundStyle(GlassInk.muted(colorScheme))
                .lineLimit(1)
        }
        .opaqueCard(padding: 15)
    }

    private func numericKpiCard(title: String, count: Int, sub: String, dot: Color?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let dot {
                    Circle().fill(dot).frame(width: 7, height: 7)
                }
                Text(title)
                    .font(GlazeType.secondary)
                    .foregroundStyle(GlassInk.secondary(colorScheme))
            }
            Text("\(count)")
                .font(GlazeType.heroMetric)
                .monospacedDigit()
                .foregroundStyle(GlassInk.primary(colorScheme))
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.22, extraBounce: 0), value: count)
                .lineLimit(1)
            Text(sub)
                .font(GlazeType.secondary)
                .monospacedDigit()
                .foregroundStyle(GlassInk.muted(colorScheme))
                .lineLimit(1)
        }
        .opaqueCard(padding: 15)
    }

    private func textKpiCard(title: String, value: String, sub: String, dot: Color?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let dot {
                    Circle().fill(dot).frame(width: 7, height: 7)
                }
                Text(title)
                    .font(GlazeType.secondary)
                    .foregroundStyle(GlassInk.secondary(colorScheme))
            }
            Text(value)
                .font(GlazeType.heroMetric)
                .foregroundStyle(GlassInk.primary(colorScheme))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)
            Text(sub)
                .font(GlazeType.secondary)
                .monospacedDigit()
                .foregroundStyle(GlassInk.muted(colorScheme))
                .lineLimit(1)
        }
        .opaqueCard(padding: 15)
    }

    /// Strictly equal-height bottom quick controls using GridRow + matched vertical expansion.
    private var quickControlsRow: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                systemProxyCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                exitProxyCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var systemProxyCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label("系统代理", systemImage: "globe")
                    .font(GlazeType.cardTitle)
                    .foregroundStyle(GlassInk.primary(colorScheme))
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
                    .font(GlazeType.secondary)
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
                        .font(GlazeType.secondary)
                        .foregroundStyle(GlassInk.muted(colorScheme))
                }
            }
            .frame(minHeight: 26)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opaqueCard(highlight: store.status.system_proxy ? .green : nil)
    }

    private var exitProxyCard: some View {
        let configured = store.status.exit_proxy_name != nil
        let canSwitch = configured && store.status.isRunning && !store.isSwitching
        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Label("住宅 IP 出口", systemImage: "house.and.flag")
                    .font(GlazeType.cardTitle)
                    .foregroundStyle(GlassInk.primary(colorScheme))
                if store.status.exit_proxy_enabled {
                    SemanticBadge(text: "已接管", tint: .green)
                }
                Spacer()
                if configured {
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { store.status.exit_proxy_enabled },
                            set: { store.toggleExitProxy($0) }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .disabled(!canSwitch)
                    .accessibilityIdentifier("exit-proxy-toggle")
                } else {
                    Button("前往设置") {
                        store.jumpToExitProxySettings()
                    }
                    .controlSize(.small)
                }
            }
            HStack(spacing: 8) {
                Text(exitProxyDetail)
                    .font(GlazeType.secondary)
                    .foregroundStyle(GlassInk.secondary(colorScheme))
                    .lineLimit(1)
                Spacer()
                if configured && !store.status.exit_proxy_enabled {
                    Button("设置") {
                        store.jumpToExitProxySettings()
                    }
                    .controlSize(.small)
                }
            }
            .frame(minHeight: 26)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opaqueCard(highlight: store.status.exit_proxy_enabled ? .green : nil)
    }

    private var exitProxyDetail: String {
        guard let name = store.status.exit_proxy_name else {
            return "未配置独立住宅出口，可在「设置」页添加 SOCKS5 / HTTP 代理"
        }
        if store.status.exit_proxy_enabled {
            return "全部出口流量经由 · \(name)"
        }
        if store.status.isRunning {
            return "\(name) · 开启后热切换至独立住宅线路"
        }
        return "\(name) · 启动代理后可热切换"
    }
}
