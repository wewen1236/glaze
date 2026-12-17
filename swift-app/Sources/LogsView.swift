import AppKit
import SwiftUI

enum LogFilterLevel: String, CaseIterable, Identifiable {
    case all = "全部"
    case error = "ERROR"
    case warn = "WARN"
    case info = "INFO"

    var id: String { rawValue }

    func matches(_ line: String) -> Bool {
        switch self {
        case .all: return true
        case .error:
            return line.contains("level=error") || line.contains("level=fatal") || line.contains("ERROR")
        case .warn:
            return line.contains("level=warning") || line.contains("level=warn") || line.contains("WARN")
        case .info:
            return line.contains("level=info") || line.contains("INFO")
        }
    }
}

struct LogsView: View {
    @Environment(AppStore.self) private var store
    @ViewState private var searchText: String = ""
    @ViewState private var level: LogFilterLevel = .all
    @ViewState private var autoScroll: Bool = true
    @ViewState private var clearedLength: Int = 0

    private var visibleRawText: String {
        if clearedLength > 0 && clearedLength <= store.logs.count {
            let idx = store.logs.index(store.logs.startIndex, offsetBy: clearedLength)
            return String(store.logs[idx...])
        }
        return store.logs
    }

    private var filteredLines: [String] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return visibleRawText
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map(String.init)
            .filter { line in
                level.matches(line) && (q.isEmpty || line.lowercased().contains(q))
            }
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if filteredLines.isEmpty {
                ContentUnavailableView {
                    Label("暂无匹配日志", systemImage: "terminal")
                } description: {
                    Text("当前内核日志级别为 \(store.settings.log_level)，可在「设置」页调整级别")
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(filteredLines.enumerated()), id: \.offset) { idx, line in
                                Text(line)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(lineColor(line))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(idx)
                            }
                        }
                        .padding(14)
                    }
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                    )
                    .padding(20)
                    .onChange(of: filteredLines.count) { _, newCount in
                        if autoScroll, newCount > 0 {
                            proxy.scrollTo(newCount - 1, anchor: .bottom)
                        }
                    }
                }
            }
        }
        .navigationTitle("日志")
        .onChange(of: store.logs.count) { _, newCount in
            if newCount < clearedLength {
                clearedLength = 0
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("筛选日志关键词…", text: $searchText)
                    .textFieldStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .frame(maxWidth: 220)

            Picker("级别", selection: $level) {
                ForEach(LogFilterLevel.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 240)

            Toggle("自动滚底", isOn: $autoScroll)
                .toggleStyle(.checkbox)

            Spacer()

            Button("清空视图") {
                clearedLength = store.logs.count
            }
            .disabled(filteredLines.isEmpty)

            Button("复制日志") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(filteredLines.joined(separator: "\n"), forType: .string)
                store.showToast("已复制日志到剪贴板", isError: false)
            }
            .disabled(filteredLines.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private func lineColor(_ line: String) -> Color {
        if LogFilterLevel.error.matches(line) { return .red }
        if LogFilterLevel.warn.matches(line) { return .orange }
        if LogFilterLevel.info.matches(line) { return .green }
        return .primary
    }
}
