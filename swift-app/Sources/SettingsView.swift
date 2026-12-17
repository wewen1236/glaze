import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @ViewState private var portDraft: String = ""
    @ViewState private var delayUrlDraft: String = ""
    @ViewState private var delayTimeoutDraft: String = ""

    private let accents: [(key: String, name: String, color: Color)] = [
        ("blue", "冰川蓝", .blue),
        ("teal", "极光青", .teal),
        ("indigo", "紫罗兰", .indigo),
        ("orange", "琥珀橙", .orange),
        ("pink", "玫瑰粉", .pink),
        ("gray", "石墨灰", .gray),
    ]

    var body: some View {
        Form {
            Section("外观与菜单栏") {
                Picker(
                    "界面外观",
                    selection: Binding(
                        get: { store.settings.appearance },
                        set: { store.updatePreferences(appearance: $0) }
                    )
                ) {
                    Text("跟随系统").tag("system")
                    Text("浅色").tag("light")
                    Text("深色").tag("dark")
                }
                .pickerStyle(.segmented)

                LabeledContent("主题强调色") {
                    HStack(spacing: 10) {
                        ForEach(accents, id: \.key) { item in
                            let selected = store.settings.accent == item.key
                            Button {
                                store.updatePreferences(accent: item.key)
                            } label: {
                                Circle()
                                    .fill(item.color)
                                    .frame(width: 20, height: 20)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.primary, lineWidth: selected ? 2 : 0)
                                            .padding(-3)
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(item.name)
                        }
                    }
                }

                Toggle(
                    "菜单栏显示实时网速",
                    isOn: Binding(
                        get: { store.settings.show_menubar_speed },
                        set: { store.updatePreferences(showMenubarSpeed: $0) }
                    )
                )

                Picker(
                    "关闭主窗口后 Dock 策略",
                    selection: Binding(
                        get: { store.settings.dock_policy },
                        set: { store.updatePreferences(dockPolicy: $0) }
                    )
                ) {
                    Text("保留 Dock 图标（常规应用）").tag("regular")
                    Text("隐藏 Dock 图标（纯菜单栏模式）").tag("accessory")
                }
            }

            Section("内核与代理") {
                LabeledContent("本地混合端口（HTTP / SOCKS5）") {
                    HStack(spacing: 8) {
                        TextField("17890", text: $portDraft)
                            .textFieldStyle(.roundedBorder)
                            .monospacedDigit()
                            .frame(width: 96)
                            .disabled(store.status.isRunning)
                        Button("保存端口") {
                            if let p = UInt16(portDraft) {
                                store.setPort(p)
                            }
                        }
                        .disabled(
                            store.status.isRunning
                                || UInt16(portDraft) == nil
                                || UInt16(portDraft) == store.settings.port
                        )
                    }
                }

                Toggle(
                    "启动应用时自动开启代理",
                    isOn: Binding(
                        get: { store.settings.auto_start },
                        set: { store.updatePreferences(autoStart: $0) }
                    )
                )

                Picker(
                    "系统代理网络服务",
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
                .disabled(store.status.system_proxy)

                LabeledContent("住宅 IP 出口") {
                    HStack(spacing: 8) {
                        Text(store.status.residential_name ?? "未配置")
                            .foregroundStyle(.secondary)
                        Button(store.status.residential_name != nil ? "更换出口" : "前往配置") {
                            store.jumpToResidentialConfig()
                        }
                        .disabled(store.status.residential_enabled)
                    }
                }
            }

            Section("诊断与日志") {
                LabeledContent("测速目标 URL") {
                    TextField("https://www.gstatic.com/generate_204", text: $delayUrlDraft)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                }

                LabeledContent("测速超时（毫秒）") {
                    HStack(spacing: 8) {
                        TextField("5000", text: $delayTimeoutDraft)
                            .textFieldStyle(.roundedBorder)
                            .monospacedDigit()
                            .frame(width: 96)
                        Button("保存测速设置") {
                            store.updatePreferences(
                                delayUrl: delayUrlDraft,
                                delayTimeoutMs: UInt32(delayTimeoutDraft)
                            )
                            store.showToast("测速参数已保存", isError: false)
                        }
                    }
                }

                Picker(
                    "Mihomo 内核日志级别",
                    selection: Binding(
                        get: { store.settings.log_level },
                        set: {
                            store.updatePreferences(logLevel: $0)
                            store.showToast("日志级别已更新，下次启动代理生效", isError: false)
                        }
                    )
                ) {
                    Text("silent（静默）").tag("silent")
                    Text("error（仅错误）").tag("error")
                    Text("warning（警告，默认）").tag("warning")
                    Text("info（常规信息）").tag("info")
                    Text("debug（调试）").tag("debug")
                }
            }

            Section("关于与数据目录") {
                LabeledContent("内核状态") {
                    Text(store.status.running_version ?? "Mihomo（未运行）")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("配置与日志目录") {
                    HStack(spacing: 8) {
                        Text(store.status.data_dir)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("在 Finder 中打开") {
                            if !store.status.data_dir.isEmpty {
                                NSWorkspace.shared.open(URL(fileURLWithPath: store.status.data_dir))
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("设置")
        .onAppear { syncDrafts() }
        .onChange(of: store.settings) { _, _ in syncDrafts() }
    }

    private func syncDrafts() {
        portDraft = "\(store.settings.port)"
        delayUrlDraft = store.settings.delay_url
        delayTimeoutDraft = "\(store.settings.delay_timeout_ms)"
    }
}
