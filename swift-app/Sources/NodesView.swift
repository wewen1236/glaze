import SwiftUI

enum NodeSortMode: String, CaseIterable, Identifiable {
    case original = "默认"
    case latency = "按延迟"
    case name = "按名称"
    var id: String { rawValue }
}

struct NodesView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @ViewState private var searchText: String = ""
    @ViewState private var sortMode: NodeSortMode = .original
    @ViewState private var hideTimeout: Bool = false
    @ViewState private var collapsedGroups: Set<String> = []
    @ViewState private var highlightedNodeKey: String? = nil

    private var visibleGroups: [(name: String, proxy: ProxyModel)] {
        store.proxies
            .compactMap { name, proxy -> (String, ProxyModel)? in
                guard proxy.all != nil else { return nil }
                if name == "GLOBAL" && store.settings.mode != "global" {
                    return nil
                }
                return (name, proxy)
            }
            .sorted { $0.0 < $1.0 }
    }

    var body: some View {
        Group {
            if !store.status.isRunning {
                ContentUnavailableView {
                    Label("代理未运行", systemImage: "network.slash")
                } description: {
                    Text("启动代理后可以切换策略组节点和并发测速")
                } actions: {
                    Button("前往概览") {
                        store.selectedTab = .overview
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if store.settings.mode == "direct" && !store.status.exit_proxy_enabled {
                ContentUnavailableView {
                    Label("当前为直连模式", systemImage: "arrow.uturn.forward")
                } description: {
                    Text("直连模式通过本机网络直接访问目标，切换到规则或全局模式后可选择节点")
                }
            } else {
                ScrollViewReader { scrollProxy in
                    VStack(spacing: 0) {
                        toolbarBar
                        Divider()
                        ScrollView {
                            LazyVStack(spacing: 14) {
                                ForEach(visibleGroups, id: \.name) { item in
                                    groupSection(name: item.name, group: item.proxy, scrollProxy: scrollProxy)
                                }
                            }
                            .padding(20)
                        }
                    }
                }
            }
        }
    }

    private var toolbarBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜索节点名称…", text: $searchText)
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
            .frame(maxWidth: 260)

            Picker("排序", selection: $sortMode) {
                ForEach(NodeSortMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 220)

            Toggle("隐藏超时", isOn: $hideTimeout)
                .toggleStyle(.checkbox)

            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private func filteredNodes(for group: ProxyModel) -> [String] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var nodes = (group.all ?? []).filter { node in
            if !query.isEmpty && !node.lowercased().contains(query) {
                return false
            }
            if hideTimeout, let delay = store.proxies[node]?.lastDelay, delay == 0 {
                return false
            }
            return true
        }
        switch sortMode {
        case .original:
            break
        case .name:
            nodes.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        case .latency:
            nodes.sort { a, b in
                let da = latencySortKey(store.proxies[a]?.lastDelay)
                let db = latencySortKey(store.proxies[b]?.lastDelay)
                if da != db { return da < db }
                return a < b
            }
        }
        return nodes
    }

    private func latencySortKey(_ delay: UInt64?) -> UInt64 {
        guard let delay else { return UInt64.max }
        return delay == 0 ? UInt64.max - 1 : delay
    }

    private func groupSection(name: String, group: ProxyModel, scrollProxy: ScrollViewProxy) -> some View {
        let collapsed = collapsedGroups.contains(name)
        let nodes = filteredNodes(for: group)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    if collapsed {
                        collapsedGroups.remove(name)
                    } else {
                        collapsedGroups.insert(name)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                            .font(GlazeType.secondary)
                            .foregroundStyle(.secondary)
                            .frame(width: 14)
                        Text(name)
                            .font(GlazeType.cardTitle)
                    }
                }
                .buttonStyle(.plain)

                SemanticBadge(text: group.type, tint: .secondary)
                if !group.now.isEmpty {
                    SemanticBadge(text: group.now, tint: .green)
                }
                Text("\(nodes.count) 个节点")
                    .font(GlazeType.secondary)
                    .monospacedDigit()
                    .foregroundStyle(GlassInk.muted(colorScheme))

                Spacer()

                if !group.now.isEmpty {
                    Button {
                        collapsedGroups.remove(name)
                        let key = "\(name)::\(group.now)"
                        highlightedNodeKey = key
                        withAnimation(.snappy(duration: 0.25)) {
                            scrollProxy.scrollTo(key, anchor: .center)
                        }
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.5))
                            if highlightedNodeKey == key {
                                highlightedNodeKey = nil
                            }
                        }
                    } label: {
                        Label("定位当前", systemImage: "scope")
                    }
                    .controlSize(.small)
                }

                Button {
                    store.delayAndSelectFastest(name)
                } label: {
                    Label("优选最快", systemImage: "wand.and.stars")
                }
                .controlSize(.small)
                .help("并发测速并自动切换到最低延迟节点")

                Button {
                    store.delayGroup(name)
                } label: {
                    Label("全部测速", systemImage: "bolt.fill")
                }
                .controlSize(.small)
            }

            if !collapsed {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 225, maximum: 340), spacing: 10)],
                    spacing: 10
                ) {
                    ForEach(nodes, id: \.self) { node in
                        let key = "\(name)::\(node)"
                        nodeCard(
                            group: name,
                            node: node,
                            selected: group.now == node,
                            highlighted: highlightedNodeKey == key
                        )
                        .id(key)
                    }
                }
            }
        }
        .opaqueCard()
    }

    private func nodeCard(group: String, node: String, selected: Bool, highlighted: Bool) -> some View {
        let info = store.proxies[node]
        let delay = info?.lastDelay
        let accent = AccentPalette.color(for: store.settings.accent)
        let (delayText, delayColor) = latencyStyle(delay)

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(GlazeType.secondary)
                            .foregroundStyle(accent)
                    }
                    Text(node)
                        .font(selected ? GlazeType.bodySemibold : GlazeType.body)
                        .lineLimit(1)
                        .help(node)
                }
                Text(info?.type ?? "")
                    .font(GlazeType.secondary)
                    .foregroundStyle(GlassInk.muted(colorScheme))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                store.delayNode(node)
            } label: {
                SemanticBadge(text: delayText, tint: delayColor)
            }
            .buttonStyle(.plain)
            .help("点击单独测速此节点")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            selected
                ? accent.opacity(0.18)
                : (colorScheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.45)),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(
                    highlighted
                        ? Color.orange
                        : (selected ? accent.opacity(0.75) : Color.primary.opacity(0.08)),
                    lineWidth: (selected || highlighted) ? 1.4 : 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            store.selectProxy(group: group, name: node)
        }
    }

    private func latencyStyle(_ delay: UInt64?) -> (String, Color) {
        guard let delay else { return ("测速", .secondary) }
        if delay == 0 { return ("超时", .red) }
        if delay < 150 { return ("\(delay) ms", .green) }
        if delay <= 400 { return ("\(delay) ms", .orange) }
        return ("\(delay) ms", .red)
    }
}
