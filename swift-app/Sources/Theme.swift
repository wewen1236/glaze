import SwiftUI

typealias ViewState<Value> = SwiftUI.State<Value>

enum AppTab: String, CaseIterable, Identifiable {
    case overview
    case nodes
    case profiles
    case rules
    case connections
    case logs
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "概览"
        case .nodes: return "节点"
        case .profiles: return "配置"
        case .rules: return "规则"
        case .connections: return "连接"
        case .logs: return "日志"
        case .settings: return "设置"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.33percent"
        case .nodes: return "network"
        case .profiles: return "doc.text"
        case .rules: return "list.bullet.rectangle"
        case .connections: return "arrow.left.arrow.right"
        case .logs: return "terminal"
        case .settings: return "gearshape"
        }
    }
}

enum AccentPalette {
    static func color(for key: String) -> Color {
        switch key {
        case "teal": return .teal
        case "indigo": return .indigo
        case "orange": return .orange
        case "pink": return .pink
        case "gray": return .gray
        default: return .blue
        }
    }

    static func colorScheme(for appearance: String) -> ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}

/// Strict Apple macOS 26 HIG Content Layer surface: opaque semantic card
/// with subtle hairline border and ambient depth (no glass-on-glass).
struct OpaqueCardModifier: ViewModifier {
    var padding: CGFloat = 16
    var highlightBorder: Color? = nil

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color(nsColor: .controlBackgroundColor),
                in: ConcentricRectangle(corners: .concentric(minimum: 14), isUniform: true)
            )
            .overlay(
                ConcentricRectangle(corners: .concentric(minimum: 14), isUniform: true)
                    .stroke(
                        highlightBorder?.opacity(0.45) ?? Color.primary.opacity(0.08),
                        lineWidth: 1
                    )
            )
            .shadow(color: Color.black.opacity(0.06), radius: 6, y: 2)
    }
}

extension View {
    func opaqueCard(padding: CGFloat = 16, highlight: Color? = nil) -> some View {
        modifier(OpaqueCardModifier(padding: padding, highlightBorder: highlight))
    }
}

struct SemanticBadge: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

func formatBytes(_ value: UInt64) -> String {
    var num = Double(value)
    let units = ["B", "KiB", "MiB", "GiB", "TiB"]
    for unit in units {
        if num < 1024.0 || unit == "TiB" {
            return String(format: "%.1f %@", num, unit)
        }
        num /= 1024.0
    }
    return "0.0 B"
}

func formatRate(_ value: UInt64) -> String {
    "\(formatBytes(value))/s"
}
