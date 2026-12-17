import AppKit
import Charts
import SwiftUI

struct OverviewView: View {
    @Environment(AppStore.self) private var store
    @ViewState private var hoveredSample: TrafficSample? = nil

    private var activePort: UInt16 {
        store.status.active_port ?? store.settings.port
    }

    private var endpoint: String {
        "127.0.0.1:\(activePort)"
    }

    private var peakRate: UInt64 {
        let maxVal = store.trafficHistory.map { max($0.upRate, $0.downRate) }.max() ?? 0
        return max(maxVal, 1024)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let drift = store.status.drift_alert {
                    driftBanner(drift)
                }
                statusBarCard
                kpiStrip
                trafficChartCard
                quickControlsRow
            }
            .padding(20)
        }
        .navigationTitle("概览")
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
                        store.status.residential_enabled
                            ? (store.status.residential_name ?? "住宅出口")
                            : (store.settings.activeProfile?.name ?? "尚未选择配置")
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    Text("·").foregroundStyle(.tertiary)
                    Text(endpoint)
                        .font(.callout.monospaced())
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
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
                sub: store.status.residential_enabled ? "住宅 IP 模式" : "模式 · \(modeLabel)",
                dot: store.status.isRunning ? .teal : nil
            )
        }
    }

    private var activeNodeSummary: String {
        if store.status.residential_enabled {
            return store.status.residential_name ?? "住宅出口"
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

    private func kpiCard(title: String, value: String, sub: String, dot: Color?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if let dot {
                    Circle().fill(dot).frame(width: 6, height: 6)
                }
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(sub)
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .opaqueCard(padding: 14)
    }

    private var trafficChartCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("实时流量")
                    .font(.headline)
                if let hovered = hoveredSample {
                    let ago = max(0, Int(Date().timeIntervalSince(hovered.timestamp)))
                    SemanticBadge(
                        text: "\(ago)s 前  ↓ \(formatRate(hovered.downRate))  ↑ \(formatRate(hovered.upRate))",
                        tint: AccentPalette.color(for: store.settings.accent)
                    )
                }
                Spacer()
                if store.status.isRunning {
                    Text("峰值 \(formatRate(peakRate)) · 最近 60 秒")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } else {
                    Text("最近 60 秒")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if store.trafficHistory.isEmpty {
                ContentUnavailableView {
                    Label("暂无实时流量", systemImage: "waveform.path.ecg")
                } description: {
                    Text(store.status.isRunning ? "等待采样数据…" : "启动代理后显示实时上下行曲线")
                }
                .frame(height: 176)
            } else {
                Chart {
                    ForEach(store.trafficHistory) { sample in
                        AreaMark(
                            x: .value("时间", sample.timestamp),
                            y: .value("下载", Double(sample.downRate))
                        )
                        .foregroundStyle(Color.green.opacity(0.16))
                        .interpolationMethod(.catmullRom)

                        LineMark(
                            x: .value("时间", sample.timestamp),
                            y: .value("下载", Double(sample.downRate))
                        )
                        .foregroundStyle(Color.green)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                        .interpolationMethod(.catmullRom)

                        LineMark(
                            x: .value("时间", sample.timestamp),
                            y: .value("上传", Double(sample.upRate))
                        )
                        .foregroundStyle(Color.blue)
                        .lineStyle(StrokeStyle(lineWidth: 1.8))
                        .interpolationMethod(.catmullRom)
                    }

                    if let hovered = hoveredSample {
                        RuleMark(x: .value("光标", hovered.timestamp))
                            .foregroundStyle(Color.secondary.opacity(0.45))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                }
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .trailing) { val in
                        AxisGridLine()
                        if let rate = val.as(Double.self) {
                            AxisValueLabel(formatRate(UInt64(max(0, rate))))
                                .font(.caption2.monospacedDigit())
                        }
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle()
                            .fill(Color.clear)
                            .contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    guard let plotFrame = proxy.plotFrame else { return }
                                    let x = location.x - geo[plotFrame].origin.x
                                    if let date: Date = proxy.value(atX: x) {
                                        hoveredSample = store.trafficHistory.min {
                                            abs($0.timestamp.timeIntervalSince(date))
                                                < abs($1.timestamp.timeIntervalSince(date))
                                        }
                                    }
                                case .ended:
                                    hoveredSample = nil
                                }
                            }
                    }
                }
                .frame(height: 176)
            }
        }
        .opaqueCard()
    }

    private var quickControlsRow: some View {
        HStack(alignment: .top, spacing: 12) {
            systemProxyCard
            residentialCard
        }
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
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                .frame(maxWidth: 160)
                .disabled(store.status.system_proxy)
                Spacer()
                if !store.status.isRunning {
                    Text("启动代理后可开启")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .opaqueCard(highlight: store.status.system_proxy ? .green : nil)
    }

    private var residentialCard: some View {
        let configured = store.status.residential_name != nil
        let canSwitch = configured && store.status.isRunning && !store.isSwitching
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("住宅 IP 出口", systemImage: "house.and.flag")
                    .font(.headline)
                if store.status.residential_enabled {
                    SemanticBadge(text: "已接管", tint: .green)
                }
                Spacer()
                if configured {
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { store.status.residential_enabled },
                            set: { store.setResidential($0) }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .disabled(!canSwitch)
                    .accessibilityIdentifier("residential-toggle")
                } else {
                    Button("去配置") {
                        store.jumpToResidentialConfig()
                    }
                    .controlSize(.small)
                }
            }
            Text(residentialDetail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .opaqueCard(highlight: store.status.residential_enabled ? .green : nil)
    }

    private var residentialDetail: String {
        guard let name = store.status.residential_name else {
            return "尚未添加住宅出口代理，点击右侧前往配置"
        }
        if store.status.residential_enabled {
            return "当前全部出口流量经由 · \(name)"
        }
        if store.status.isRunning {
            return "\(name) · 关闭时走常规服务器线路"
        }
        return "\(name) · 启动代理后可热切换"
    }
}
