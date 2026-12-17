import AppKit
import SwiftUI

/// Crisp macOS monochrome template icon echoing Glaze's overlapping twin-diamond facets mark.
enum GlazeMenuBarGlyph {
    static let runningImage: NSImage = makeGlazeFacets(active: true)
    static let stoppedImage: NSImage = makeGlazeFacets(active: false)

    private static func diamondPath(center: CGPoint, side: CGFloat, radius: CGFloat) -> CGPath {
        let half = side / 2.0
        let local = CGPath(
            roundedRect: CGRect(x: -half, y: -half, width: side, height: side),
            cornerWidth: radius,
            cornerHeight: radius,
            transform: nil
        )
        var t = CGAffineTransform(translationX: center.x, y: center.y)
            .rotated(by: .pi / 4.0)
        return local.copy(using: &t)!
    }

    private static func makeGlazeFacets(active: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            let side: CGFloat = 8.4
            let radius: CGFloat = 1.9
            let dx: CGFloat = 2.95
            let left = diamondPath(center: CGPoint(x: rect.midX - dx, y: rect.midY), side: side, radius: radius)
            let right = diamondPath(center: CGPoint(x: rect.midX + dx, y: rect.midY), side: side, radius: radius)

            if active {
                // Solid left facet + stroked right glass facet, with crisp luminous cutout in the overlap window
                ctx.saveGState()
                let combined = CGMutablePath()
                combined.addPath(left)
                combined.addPath(right)
                ctx.setFillColor(NSColor.black.cgColor)
                // Fill left minus right overlap using even-odd clip on left
                ctx.addPath(left)
                ctx.clip()
                let mask = CGMutablePath()
                mask.addRect(rect)
                mask.addPath(right)
                ctx.addPath(mask)
                ctx.clip(using: .evenOdd)
                ctx.fill(rect)
                ctx.restoreGState()

                // Right glazed facet crisp outline
                ctx.setStrokeColor(NSColor.black.cgColor)
                ctx.setLineWidth(1.55)
                ctx.addPath(right)
                ctx.strokePath()
            } else {
                // Stopped state: clean twin outlines at subtle opacity
                ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.55).cgColor)
                ctx.setLineWidth(1.35)
                ctx.addPath(left)
                ctx.strokePath()
                ctx.addPath(right)
                ctx.strokePath()
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}

struct MenuBarLabelView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        HStack(spacing: 4) {
            if store.status.drift_alert != nil || store.startupError != nil {
                Image(systemName: "exclamationmark.triangle.fill")
            } else {
                Image(nsImage: store.status.isRunning ? GlazeMenuBarGlyph.runningImage : GlazeMenuBarGlyph.stoppedImage)
            }
            if store.settings.show_menubar_speed && store.status.isRunning {
                SmoothRateText(
                    targetBytesPerSec: store.telemetry.down_rate,
                    isActive: true,
                    font: .system(size: 11.5, weight: .medium),
                    color: .primary
                )
            }
        }
    }
}

struct MenuBarPopoverView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openWindow) private var openWindow
    @ViewState private var isPopoverOpen: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header: proxy status + start/stop switch
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(
                                store.status.drift_alert != nil
                                    ? Color.orange
                                    : (store.status.isRunning ? Color.green : Color.secondary.opacity(0.45))
                            )
                            .frame(width: 8, height: 8)
                        Text(store.status.isRunning ? "Glaze 运行中" : "Glaze 已停止")
                            .font(GlazeType.cardTitle)
                    }
                    Text(
                        store.status.isRunning
                            ? "127.0.0.1:\(store.status.active_port ?? store.settings.port)"
                            : (store.settings.activeProfile?.name ?? "尚未选择配置")
                    )
                    .font(GlazeType.monoSecondary)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle(
                    "",
                    isOn: Binding(
                        get: { store.status.isRunning },
                        set: { _ in store.toggleProxy() }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(store.isSwitching || (!store.status.isRunning && store.settings.activeProfile == nil))
            }

            if let drift = store.status.drift_alert {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(drift)
                        .font(.caption)
                        .lineLimit(2)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
            }

            // Mode segmented control (or Residential Exit active indicator)
            if store.status.exit_proxy_enabled {
                HStack(spacing: 6) {
                    Image(systemName: "house.and.flag.fill").foregroundStyle(.green)
                    Text("住宅 IP 出口已接管 · \(store.status.exit_proxy_name ?? "")")
                        .font(GlazeType.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
            } else {
                Picker(
                    "路由模式",
                    selection: Binding(
                        get: { store.settings.mode },
                        set: { store.setMode($0) }
                    )
                ) {
                    Text("规则").tag("rule")
                    Text("全局").tag("global")
                    Text("直连").tag("direct")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            // Live tabular smooth rates
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("↓ 下载")
                        .font(GlazeType.badge)
                        .foregroundStyle(.secondary)
                    SmoothRateText(
                        targetBytesPerSec: store.telemetry.down_rate,
                        isActive: store.status.isRunning && isPopoverOpen,
                        font: GlazeType.bodySemibold,
                        color: GlazeChartPalette.download(colorScheme)
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 3) {
                    Text("↑ 上传")
                        .font(GlazeType.badge)
                        .foregroundStyle(.secondary)
                    SmoothRateText(
                        targetBytesPerSec: store.telemetry.up_rate,
                        isActive: store.status.isRunning && isPopoverOpen,
                        font: GlazeType.bodySemibold,
                        color: GlazeChartPalette.upload(colorScheme)
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 3) {
                    Text("连接")
                        .font(GlazeType.badge)
                        .foregroundStyle(.secondary)
                    Text("\(store.telemetry.connection_count)")
                        .font(GlazeType.bodySemibold)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
            }
            .padding(10)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))

            // Quick toggles: System Proxy + Residential IP Exit
            VStack(spacing: 8) {
                HStack {
                    Label("系统代理（\(store.settings.service)）", systemImage: "globe")
                        .font(GlazeType.bodyMedium)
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
                    .controlSize(.small)
                    .disabled(!store.status.isRunning && !store.status.system_proxy)
                }

                HStack {
                    Label(
                        store.status.exit_proxy_name.map { "住宅 IP（\($0)）" } ?? "住宅 IP 出口",
                        systemImage: "house.and.flag"
                    )
                    .font(GlazeType.bodyMedium)
                    .lineLimit(1)
                    Spacer()
                    if store.status.exit_proxy_name != nil {
                        Toggle(
                            "",
                            isOn: Binding(
                                get: { store.status.exit_proxy_enabled },
                                set: { store.toggleExitProxy($0) }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .disabled(!store.status.isRunning || store.isSwitching)
                    } else {
                        Button("去设置") {
                            store.setWindowVisible(true)
                            store.jumpToExitProxySettings()
                            NSApplication.shared.activate(ignoringOtherApps: true)
                            openWindow(id: "main")
                        }
                        .controlSize(.small)
                    }
                }
            }

            // Primary strategy group quick node picker
            if store.status.isRunning,
               store.settings.mode != "direct",
               let group = store.primarySelectorGroup,
               let nodes = group.proxy.all,
               !nodes.isEmpty
            {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(group.name)
                            .font(GlazeType.secondary)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(group.proxy.now)
                            .font(GlazeType.secondary)
                            .foregroundStyle(.green)
                            .lineLimit(1)
                    }
                    ScrollView {
                        VStack(spacing: 3) {
                            ForEach(nodes.prefix(12), id: \.self) { node in
                                let selected = group.proxy.now == node
                                Button {
                                    store.selectProxy(group: group.name, name: node)
                                } label: {
                                    HStack {
                                        Image(systemName: selected ? "checkmark" : "")
                                            .font(GlazeType.badge)
                                            .frame(width: 14)
                                            .foregroundStyle(AccentPalette.color(for: store.settings.accent))
                                        Text(node)
                                            .font(GlazeType.body)
                                            .lineLimit(1)
                                        Spacer()
                                        if let delay = store.proxies[node]?.lastDelay {
                                            Text(delay == 0 ? "超时" : "\(delay) ms")
                                                .font(GlazeType.badge)
                                                .monospacedDigit()
                                                .foregroundStyle(
                                                    delay == 0 ? .red : (delay < 150 ? .green : (delay <= 400 ? .orange : .red))
                                                )
                                        }
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(
                                        selected ? Color.primary.opacity(0.08) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 6)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(height: min(CGFloat(min(nodes.count, 12)) * 32.0 + 4.0, 152.0))
                }
            }

            Divider()

            HStack {
                Button {
                    store.setWindowVisible(true)
                    NSApplication.shared.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                } label: {
                    Label("打开主窗口", systemImage: "macwindow")
                }
                Spacer()
                Button("彻底退出", role: .destructive) {
                    store.shutdown()
                    NSApplication.shared.terminate(nil)
                }
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 320)
        .tint(AccentPalette.color(for: store.settings.accent))
        .preferredColorScheme(AccentPalette.colorScheme(for: store.settings.appearance))
        .onAppear { isPopoverOpen = true }
        .onDisappear { isPopoverOpen = false }
    }
}
