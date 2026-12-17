import AppKit
import SwiftUI

/// Crisp macOS monochrome template icon echoing Glaze's interlocking twin-loop mark.
enum GlazeMenuBarGlyph {
    static let runningImage: NSImage = makeTwinLoop(active: true)
    static let stoppedImage: NSImage = makeTwinLoop(active: false)

    private static func makeTwinLoop(active: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            let center = CGPoint(x: rect.midX, y: rect.midY)
            let pill = CGRect(x: -7.2, y: -3.2, width: 14.4, height: 6.4)
            let radius: CGFloat = 3.2

            let strokeColor = NSColor.black.withAlphaComponent(active ? 1.0 : 0.48).cgColor
            ctx.setStrokeColor(strokeColor)
            ctx.setLineWidth(active ? 1.75 : 1.45)

            // First tilted loop (+45 deg)
            ctx.saveGState()
            ctx.translateBy(x: center.x, y: center.y)
            ctx.rotate(by: .pi / 4)
            let p1 = CGPath(roundedRect: pill, cornerWidth: radius, cornerHeight: radius, transform: nil)
            ctx.addPath(p1)
            ctx.strokePath()
            ctx.restoreGState()

            // Second interlocking loop (-45 deg)
            ctx.saveGState()
            ctx.translateBy(x: center.x, y: center.y)
            ctx.rotate(by: -.pi / 4)
            let p2 = CGPath(roundedRect: pill, cornerWidth: radius, cornerHeight: radius, transform: nil)
            ctx.addPath(p2)
            ctx.strokePath()
            ctx.restoreGState()

            // Crisp active center node dot when running
            if active {
                ctx.setFillColor(NSColor.black.cgColor)
                ctx.fillEllipse(in: CGRect(x: center.x - 1.4, y: center.y - 1.4, width: 2.8, height: 2.8))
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
                Text(formatRate(store.telemetry.down_rate))
                    .font(.caption2)
                    .monospacedDigit()
            }
        }
    }
}

struct MenuBarPopoverView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openWindow) private var openWindow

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
                            .font(.headline)
                    }
                    Text(
                        store.status.isRunning
                            ? "127.0.0.1:\(store.status.active_port ?? store.settings.port)"
                            : (store.settings.activeProfile?.name ?? "尚未选择配置")
                    )
                    .font(.caption.monospaced())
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

            // Mode segmented control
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

            // Live tabular rates
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("↓ 下载")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(formatRate(store.telemetry.down_rate))
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.green)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    Text("↑ 上传")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(formatRate(store.telemetry.up_rate))
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.blue)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    Text("连接")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("\(store.telemetry.connection_count)")
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                }
            }
            .padding(10)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))

            // Quick toggle: System Proxy
            HStack {
                Label("系统代理（\(store.settings.service)）", systemImage: "globe")
                    .font(.callout)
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
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(group.proxy.now)
                            .font(.caption)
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
                                            .font(.caption2.weight(.bold))
                                            .frame(width: 12)
                                            .foregroundStyle(AccentPalette.color(for: store.settings.accent))
                                        Text(node)
                                            .font(.callout)
                                            .lineLimit(1)
                                        Spacer()
                                        if let delay = store.proxies[node]?.lastDelay {
                                            Text(delay == 0 ? "超时" : "\(delay) ms")
                                                .font(.caption2)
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
                    .frame(maxHeight: 150)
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
    }
}
