import SwiftUI

struct ConnectionsView: View {
    @Environment(AppStore.self) private var store
    @ViewState private var searchText: String = ""
    @ViewState private var sortByTraffic: Bool = false

    private var filteredConnections: [ConnectionModel] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var list = store.connections.filter { conn in
            if q.isEmpty { return true }
            let host = conn.metadata.host.isEmpty ? conn.metadata.destinationIP : conn.metadata.host
            return host.lowercased().contains(q)
                || conn.rule.lowercased().contains(q)
                || conn.chains.contains { $0.lowercased().contains(q) }
        }
        if sortByTraffic {
            list.sort { ($0.download + $0.upload) > ($1.download + $1.upload) }
        }
        return list
    }

    private var totalDownload: UInt64 {
        store.connections.reduce(0) { $0 + $1.download }
    }

    private var totalUpload: UInt64 {
        store.connections.reduce(0) { $0 + $1.upload }
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if store.connections.isEmpty {
                ContentUnavailableView {
                    Label("暂无活动连接", systemImage: "arrow.left.arrow.right")
                } description: {
                    Text(store.status.isRunning ? "经过本地代理的 TCP / UDP 连接将实时显示于此" : "启动代理后显示实时活动连接")
                }
            } else if filteredConnections.isEmpty {
                ContentUnavailableView {
                    Label("没有匹配的连接", systemImage: "magnifyingglass")
                } description: {
                    Text("请调整筛选条件")
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(filteredConnections.enumerated()), id: \.element.id) { idx, conn in
                            if idx > 0 {
                                Divider().padding(.leading, 14)
                            }
                            connectionRow(conn)
                        }
                    }
                    .opaqueCard(padding: 4)
                    .padding(20)
                }
            }
        }
        .navigationTitle("连接")
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("筛选域名、IP、规则或代理链…", text: $searchText)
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
            .frame(maxWidth: 280)

            Toggle("按流量排序", isOn: $sortByTraffic)
                .toggleStyle(.checkbox)

            Spacer()

            if !store.connections.isEmpty {
                SemanticBadge(
                    text: "\(store.connections.count) 条 · ↓ \(formatBytes(totalDownload)) · ↑ \(formatBytes(totalUpload))",
                    tint: .secondary
                )
            }

            Button("断开全部", role: .destructive) {
                store.closeConnection(nil)
            }
            .disabled(store.connections.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private func connectionRow(_ conn: ConnectionModel) -> some View {
        let host = conn.metadata.host.isEmpty ? conn.metadata.destinationIP : conn.metadata.host
        let isUdp = conn.metadata.network.lowercased() == "udp"
        return HStack(spacing: 12) {
            SemanticBadge(text: conn.metadata.network.uppercased(), tint: isUdp ? .orange : .blue)
            VStack(alignment: .leading, spacing: 3) {
                Text(host)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                    .help(host)
                Text("\(conn.rule)  ·  \(conn.chains.joined(separator: " → "))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            HStack(spacing: 10) {
                Text("↓ \(formatBytes(conn.download))")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Text("↑ \(formatBytes(conn.upload))")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Button("断开") {
                store.closeConnection(conn.id)
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}
