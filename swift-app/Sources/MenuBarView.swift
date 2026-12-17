import AppKit
import SwiftUI

struct MenuBarLabelView: View {
    @Environment(AppStore.self) private var store

    private var iconName: String {
        if store.status.drift_alert != nil || store.startupError != nil {
            return "exclamationmark.triangle.fill"
        }
        return store.status.isRunning ? "bolt.horizontal.circle.fill" : "bolt.horizontal.circle"
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: iconName)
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
                        Text(store.status.isRunning ? "Verge Glass 运行中" : "Verge Glass 已停止")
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
            if store.status.residential_enabled {
                HStack(spacing: 6) {
                    Image(systemName: "house.and.flag.fill").foregroundStyle(.green)
                    Text("住宅出口已接管 · \(store.status.residential_name ?? "")")
                        .font(.caption.weight(.medium))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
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

            // Quick toggles: System Proxy + Residential Exit
            VStack(spacing: 8) {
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

                if let resName = store.status.residential_name {
                    HStack {
                        Label("住宅出口（\(resName)）", systemImage: "house.and.flag")
                            .font(.callout)
                            .lineLimit(1)
                        Spacer()
                        Toggle(
                            "",
                            isOn: Binding(
                                get: { store.status.residential_enabled },
                                set: { store.setResidential($0) }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .disabled(!store.status.isRunning || store.isSwitching)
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
