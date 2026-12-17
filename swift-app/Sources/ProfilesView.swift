import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum ProfileSheet: Identifiable {
    case subscription
    case shadowsocks
    case residential
    case rename(ProfileModel)
    case editYaml(ProfileModel)

    var id: String {
        switch self {
        case .subscription: return "sub"
        case .shadowsocks: return "ss"
        case .residential: return "res"
        case .rename(let p): return "rename-\(p.id)"
        case .editYaml(let p): return "yaml-\(p.id)"
        }
    }
}

struct ProfilesView: View {
    @Environment(AppStore.self) private var store
    @ViewState private var activeSheet: ProfileSheet? = nil
    @ViewState private var confirmDeleteId: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            actionToolbar
            Divider()
            ScrollView {
                if store.settings.profiles.isEmpty {
                    ContentUnavailableView {
                        Label("尚未添加任何配置", systemImage: "doc.text")
                    } description: {
                        Text("点击上方按钮导入本地 Mihomo YAML、添加订阅或配置 Shadowsocks 节点")
                    }
                    .padding(.top, 60)
                } else {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 340, maximum: 560), spacing: 12)],
                        spacing: 12
                    ) {
                        ForEach(store.settings.profiles) { profile in
                            profileCard(profile)
                        }
                    }
                    .padding(20)
                }
            }
        }
        .navigationTitle("配置")
        .onAppear {
            if store.pendingResidentialImport {
                store.pendingResidentialImport = false
                activeSheet = .residential
            }
        }
        .onChange(of: store.pendingResidentialImport) { _, pending in
            if pending {
                store.pendingResidentialImport = false
                activeSheet = .residential
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .subscription:
                SubscriptionImportSheet()
            case .shadowsocks:
                ShadowsocksImportSheet()
            case .residential:
                ResidentialImportSheet()
            case .rename(let profile):
                RenameProfileSheet(profile: profile)
            case .editYaml(let profile):
                YamlEditorSheet(profile: profile)
            }
        }
    }

    private var actionToolbar: some View {
        HStack(spacing: 10) {
            Button {
                pickLocalYaml()
            } label: {
                Label("导入 YAML", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.borderedProminent)

            Button {
                activeSheet = .subscription
            } label: {
                Label("添加订阅", systemImage: "link.badge.plus")
            }

            Button {
                activeSheet = .shadowsocks
            } label: {
                Label("Shadowsocks", systemImage: "server.rack")
            }

            Button {
                activeSheet = .residential
            } label: {
                Label(
                    store.status.residential_name != nil ? "更换住宅出口" : "添加住宅出口",
                    systemImage: "house.and.flag"
                )
            }
            .disabled(store.status.residential_enabled)

            Spacer()

            Button {
                if !store.status.data_dir.isEmpty {
                    NSWorkspace.shared.open(URL(fileURLWithPath: store.status.data_dir))
                }
            } label: {
                Label("在 Finder 中打开", systemImage: "folder")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private func profileCard(_ profile: ProfileModel) -> some View {
        let isActive = store.settings.active == profile.id
        let isStopped = !store.status.isRunning
        let (kindText, kindColor): (String, Color) = {
            if profile.tunnel != nil { return ("SSH 转发 · TCP", .indigo) }
            if profile.subscription != nil { return ("HTTPS 订阅", .blue) }
            return ("本地配置", .secondary)
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(profile.name)
                    .font(.headline)
                    .lineLimit(1)
                    .help(profile.name)
                if isActive {
                    SemanticBadge(text: "使用中", tint: .green)
                }
                Spacer()
                SemanticBadge(text: kindText, tint: kindColor)
            }

            HStack(spacing: 8) {
                if !isActive {
                    Button("选用") {
                        store.activateProfile(id: profile.id)
                    }
                    .controlSize(.small)
                    .disabled(!isStopped)
                }
                if profile.subscription != nil {
                    Button("更新订阅") {
                        store.refreshSubscription(id: profile.id)
                    }
                    .controlSize(.small)
                }
                Button("重命名") {
                    activeSheet = .rename(profile)
                }
                .controlSize(.small)
                Button("编辑 YAML") {
                    activeSheet = .editYaml(profile)
                }
                .controlSize(.small)

                Spacer()

                if confirmDeleteId == profile.id {
                    Button("确认移除", role: .destructive) {
                        store.removeProfile(id: profile.id)
                        confirmDeleteId = nil
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    Button("取消") {
                        confirmDeleteId = nil
                    }
                    .controlSize(.small)
                } else {
                    Button("移除", role: .destructive) {
                        confirmDeleteId = profile.id
                    }
                    .controlSize(.small)
                    .disabled(!isStopped)
                }
            }
        }
        .opaqueCard(highlight: isActive ? AccentPalette.color(for: store.settings.accent) : nil)
    }

    private func pickLocalYaml() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            UTType(filenameExtension: "yaml") ?? .plainText,
            UTType(filenameExtension: "yml") ?? .plainText,
        ]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            store.addFile(url.path)
        }
    }
}

private struct SecretInputRow: View {
    let placeholder: String
    @Binding var text: String
    @ViewState private var revealed: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            if revealed {
                TextField(placeholder, text: $text)
            } else {
                SecureField(placeholder, text: $text)
            }
            Button {
                revealed.toggle()
            } label: {
                Image(systemName: revealed ? "eye.slash" : "eye")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(revealed ? "隐藏" : "显示")
        }
    }
}

private struct SubscriptionImportSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @ViewState private var name = ""
    @ViewState private var url = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("添加 HTTPS 订阅").font(.title3.bold())
            Form {
                TextField("名称", text: $name, prompt: Text("例如 机场订阅"))
                LabeledContent("订阅链接") {
                    SecretInputRow(placeholder: "https://…", text: $url)
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存配置") {
                    store.addSubscription(name: name, url: url)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || url.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}

private struct ShadowsocksImportSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @ViewState private var name = ""
    @ViewState private var host = ""
    @ViewState private var port = "18443"
    @ViewState private var password = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("添加 Shadowsocks 2022").font(.title3.bold())
            Form {
                TextField("名称", text: $name, prompt: Text("例如 Lightsail"))
                TextField("服务器", text: $host, prompt: Text("域名或 IP 地址"))
                TextField("端口", text: $port, prompt: Text("18443"))
                LabeledContent("密码") {
                    SecretInputRow(placeholder: "2022-blake3-aes-256-gcm 密码", text: $password)
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存配置") {
                    if let p = UInt16(port) {
                        store.addShadowsocks(name: name, host: host, port: p, password: password)
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(UInt16(port) == nil || host.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}

private struct ResidentialImportSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @ViewState private var name = ""
    @ViewState private var proto = "socks5"
    @ViewState private var host = ""
    @ViewState private var port = "1080"
    @ViewState private var username = ""
    @ViewState private var password = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("配置住宅 IP 出口").font(.title3.bold())
            Form {
                TextField("名称", text: $name, prompt: Text("例如 日本住宅"))
                Picker("协议", selection: $proto) {
                    Text("SOCKS5").tag("socks5")
                    Text("HTTP").tag("http")
                    Text("HTTPS").tag("https")
                }
                TextField("服务器", text: $host, prompt: Text("域名或 IP 地址"))
                TextField("端口", text: $port, prompt: Text("1080"))
                TextField("用户名", text: $username, prompt: Text("无认证时留空"))
                LabeledContent("密码") {
                    SecretInputRow(placeholder: "无认证时留空", text: $password)
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存住宅出口") {
                    if let p = UInt16(port) {
                        store.addResidential(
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
                .disabled(UInt16(port) == nil || host.trimmingCharacters(in: .whitespaces).isEmpty || name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}

private struct RenameProfileSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let profile: ProfileModel
    @ViewState private var newName: String

    init(profile: ProfileModel) {
        self.profile = profile
        self._newName = ViewState(initialValue: profile.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("重命名配置").font(.title3.bold())
            TextField("新名称", text: $newName)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    store.renameProfile(id: profile.id, name: newName)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
    }
}

private struct YamlEditorSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let profile: ProfileModel
    @ViewState private var yamlText: String

    init(profile: ProfileModel) {
        self.profile = profile
        self._yamlText = ViewState(initialValue: profile.yaml)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("编辑配置 · \(profile.name)")
                    .font(.title3.bold())
                Spacer()
                Text("保存时自动执行 Mihomo YAML 校验")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            TextEditor(text: $yamlText)
                .font(.system(.callout, design: .monospaced))
                .padding(8)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                )
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("校验并保存") {
                    store.updateProfileYaml(id: profile.id, yaml: yamlText)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 680, height: 500)
    }
}
