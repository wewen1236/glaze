import SwiftUI

struct RulesView: View {
    @Environment(AppStore.self) private var store
    @ViewState private var searchText: String = ""

    private var filteredRules: [RuleModel] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return store.rules }
        return store.rules.filter { rule in
            rule.payload.lowercased().contains(q)
                || rule.type.lowercased().contains(q)
                || rule.proxy.lowercased().contains(q)
        }
    }

    var body: some View {
        Group {
            if !store.status.isRunning {
                ContentUnavailableView {
                    Label("代理未运行", systemImage: "list.bullet.rectangle")
                } description: {
                    Text("启动代理后可检视当前生效的分流规则")
                }
            } else {
                VStack(spacing: 0) {
                    toolbar
                    Divider()
                    if filteredRules.isEmpty {
                        ContentUnavailableView {
                            Label("没有匹配的规则", systemImage: "magnifyingglass")
                        } description: {
                            Text(store.rules.isEmpty ? "当前配置未返回分流规则" : "请尝试调整搜索关键词")
                        }
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(filteredRules.enumerated()), id: \.offset) { idx, rule in
                                    if idx > 0 {
                                        Divider().padding(.leading, 14)
                                    }
                                    ruleRow(rule)
                                }
                            }
                            .opaqueCard(padding: 4)
                            .padding(20)
                        }
                    }
                }
            }
        }
        .navigationTitle("规则")
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜索规则载荷、类型或目标策略…", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .frame(maxWidth: 320)

            Spacer()

            SemanticBadge(
                text: "\(filteredRules.count) / \(store.rules.count) 条规则",
                tint: .secondary
            )
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private func ruleRow(_ rule: RuleModel) -> some View {
        HStack(spacing: 12) {
            SemanticBadge(text: rule.type, tint: .secondary)
                .frame(minWidth: 112, alignment: .leading)
            Text(rule.payload.isEmpty ? "（全部剩余流量）" : rule.payload)
                .font(.callout.monospaced())
                .foregroundStyle(rule.payload.isEmpty ? .secondary : .primary)
                .textSelection(.enabled)
                .lineLimit(1)
            Spacer()
            SemanticBadge(text: rule.proxy, tint: policyTint(rule.proxy))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func policyTint(_ policy: String) -> Color {
        switch policy.uppercased() {
        case "DIRECT": return .green
        case "REJECT", "REJECT-DROP": return .red
        default: return AccentPalette.color(for: store.settings.accent)
        }
    }
}
