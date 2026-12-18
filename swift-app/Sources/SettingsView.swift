import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @ViewState private var portDraft: String = ""
    @ViewState private var delayUrlDraft: String = ""
    @ViewState private var delayTimeoutDraft: String = ""
    @ViewState private var showExitProxySheet: Bool = false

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
                    "登录 macOS 时自动启动",
                    isOn: Binding(
                        get: { store.launchAtLogin },
                        set: { store.setLaunchAtLogin($0) }
                    )
                )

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

            Section("背景与材质（覆盖全窗与侧边栏）") {
                Picker(
                    "背景模式",
                    selection: Binding(
                        get: { store.settings.background_mode },
                        set: { store.updatePreferences(backgroundMode: $0) }
                    )
                ) {
                    Text("内置预设").tag("preset")
                    Text("自定义图片").tag("image")
                    Text("纯系统底色").tag("none")
                }
                .pickerStyle(.segmented)

                if store.settings.background_mode == "preset" {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("精选弥散渐变预设")
                            .font(GlazeType.secondary)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            ForEach(BackgroundPreset.allCases) { preset in
                                let selected = store.settings.background_preset == preset.rawValue
                                Button {
                                    store.updatePreferences(
                                        backgroundMode: "preset",
                                        backgroundPreset: preset.rawValue
                                    )
                                } label: {
                                    VStack(spacing: 5) {
                                        PresetBackdropView(
                                            preset: preset,
                                            isDark: colorScheme == .dark
                                        )
                                        .frame(width: 68, height: 42)
                                        .clipShape(RoundedRectangle(cornerRadius: 9))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 9)
                                                .stroke(
                                                    selected
                                                        ? AccentPalette.color(for: store.settings.accent)
                                                        : Color.primary.opacity(0.14),
                                                    lineWidth: selected ? 2.2 : 1
                                                )
                                        )
                                        Text(preset.title)
                                            .font(GlazeType.badge)
                                            .foregroundStyle(selected ? .primary : .secondary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                if store.settings.background_mode == "image" {
                    LabeledContent("自定义背景图片") {
                        HStack(spacing: 8) {
                            if let path = store.settings.background_image {
                                Text(URL(fileURLWithPath: path).lastPathComponent)
                                    .font(GlazeType.monoSecondary)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("尚未选择图片")
                                    .font(GlazeType.secondary)
                                    .foregroundStyle(GlassInk.muted(colorScheme))
                            }
                            Button("选择图片…") {
                                pickBackgroundImage()
                            }
                            if store.settings.background_image != nil {
                                Button("清除", role: .destructive) {
                                    store.setBackgroundImage(nil)
                                }
                            }
                        }
                    }
                }

                if store.settings.background_mode != "none" {
                    LabeledContent {
                        HStack(spacing: 10) {
                            Slider(
                                value: Binding(
                                    get: { store.settings.background_blur },
                                    set: { store.updatePreferences(backgroundBlur: $0) }
                                ),
                                in: 0...40,
                                step: 1
                            )
                            Text("\(Int(store.settings.background_blur)) pt")
                                .font(GlazeType.secondary)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 46, alignment: .trailing)
                        }
                    } label: {
                        Text("背景模糊度")
                    }

                    LabeledContent {
                        HStack(spacing: 10) {
                            Slider(
                                value: Binding(
                                    get: { store.settings.background_scrim },
                                    set: { store.updatePreferences(backgroundScrim: $0) }
                                ),
                                in: 0.05...0.70,
                                step: 0.02
                            )
                            Text("\(Int(store.settings.background_scrim * 100))%")
                                .font(GlazeType.secondary)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 46, alignment: .trailing)
                        }
                    } label: {
                        Text("护眼遮罩强度")
                    }

                    LabeledContent {
                        HStack(spacing: 10) {
                            Slider(
                                value: Binding(
                                    get: { store.settings.card_opacity },
                                    set: { store.updatePreferences(cardOpacity: $0) }
                                ),
                                in: 0.10...0.85,
                                step: 0.02
                            )
                            Text("\(Int(store.settings.card_opacity * 100))%")
                                .font(GlazeType.secondary)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 46, alignment: .trailing)
                        }
                    } label: {
                        Text("卡片乳白度（越低越通透）")
                    }

                    HStack {
                        Text("卡片采用 macOS 26 原生 Liquid Glass 实时模糊，并按壁纸亮度自动校准遮罩，确保文字清晰。")
                            .font(GlazeType.secondary)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("恢复极省内存纯底色") {
                            store.updatePreferences(
                                backgroundMode: "none",
                                backgroundPreset: "mist_blue",
                                backgroundBlur: 4.0,
                                backgroundScrim: 0.18,
                                cardOpacity: 0.36
                            )
                        }
                        .controlSize(.small)
                    }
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

                LabeledContent("住宅 IP 出口（独立 SOCKS5 / HTTP）") {
                    HStack(spacing: 8) {
                        Text(store.status.exit_proxy_name != nil ? "已配置" : "未配置")
                            .font(GlazeType.secondary)
                            .foregroundStyle(.secondary)
                        Button(store.status.exit_proxy_name != nil ? "编辑 / 更换" : "配置住宅 IP") {
                            showExitProxySheet = true
                        }
                        .disabled(store.status.exit_proxy_enabled)
                        if store.status.exit_proxy_name != nil {
                            Button("清除", role: .destructive) {
                                store.clearExitProxy()
                            }
                            .disabled(store.status.exit_proxy_enabled)
                        }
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
                            .font(GlazeType.monoSecondary)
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
        .scrollContentBackground(.hidden)
        .onAppear {
            syncDrafts()
            if store.pendingExitProxySheet {
                store.pendingExitProxySheet = false
                showExitProxySheet = true
            }
        }
        .onChange(of: store.pendingExitProxySheet) { _, pending in
            if pending {
                store.pendingExitProxySheet = false
                showExitProxySheet = true
            }
        }
        .onChange(of: store.settings) { _, _ in syncDrafts() }
        .sheet(isPresented: $showExitProxySheet) {
            ExitProxySettingsSheet()
        }
    }

    private func syncDrafts() {
        portDraft = "\(store.settings.port)"
        delayUrlDraft = store.settings.delay_url
        delayTimeoutDraft = "\(store.settings.delay_timeout_ms)"
    }

    private func pickBackgroundImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .webP]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            store.setBackgroundImage(url.path)
        }
    }
}

private struct ExitProxySettingsSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @ViewState private var name = ""
    @ViewState private var proto = "socks5"
    @ViewState private var host = ""
    @ViewState private var port = "1080"
    @ViewState private var username = ""
    @ViewState private var password = ""
    @ViewState private var showPassword = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("配置住宅 IP 出口").font(GlazeType.sheetTitle)
            Form {
                TextField("名称", text: $name, prompt: Text("例如 静态住宅出口"))
                Picker("协议", selection: $proto) {
                    Text("SOCKS5").tag("socks5")
                    Text("HTTP").tag("http")
                    Text("HTTPS").tag("https")
                }
                TextField("服务器", text: $host, prompt: Text("域名或 IP 地址"))
                TextField("端口", text: $port, prompt: Text("1080"))
                TextField("用户名", text: $username, prompt: Text("无认证时留空"))
                LabeledContent("密码") {
                    HStack(spacing: 6) {
                        if showPassword {
                            TextField("无认证时留空", text: $password)
                        } else {
                            SecureField("无认证时留空", text: $password)
                        }
                        Button {
                            showPassword.toggle()
                        } label: {
                            Image(systemName: showPassword ? "eye.slash" : "eye")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存出口配置") {
                    if let p = UInt16(port) {
                        store.saveExitProxy(
                            name: name,
                            protocol: proto,
                            host: host,
                            port: p,
                            username: username,
                            password: password
                        )
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    UInt16(port) == nil
                        || host.trimmingCharacters(in: .whitespaces).isEmpty
                        || name.trimmingCharacters(in: .whitespaces).isEmpty
                )
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
