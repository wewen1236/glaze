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

/// High-contrast, non-vibrant ink tokens that resist AppKit vibrancy washout
/// on frosted/liquid glass surfaces over colorful wallpapers.
enum GlassInk {
    static func primary(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.97, green: 0.98, blue: 1.00)
            : Color(red: 0.04, green: 0.05, blue: 0.08)
    }

    static func secondary(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.86, green: 0.89, blue: 0.95).opacity(0.90)
            : Color(red: 0.11, green: 0.14, blue: 0.20).opacity(0.84)
    }

    static func muted(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.74, green: 0.79, blue: 0.88).opacity(0.82)
            : Color(red: 0.18, green: 0.22, blue: 0.30).opacity(0.74)
    }
}

/// Genuine macOS 26 Liquid Glass card when a custom/preset background is active
/// (`.glassEffect(.regular.tint(...))` with real localized backdrop blur + crisp specular rim),
/// falling back to clean opaque semantic cards when background is disabled (`none`).
struct OpaqueCardModifier: ViewModifier {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    var padding: CGFloat = 16
    var highlightBorder: Color? = nil

    func body(content: Content) -> some View {
        let shape = ConcentricRectangle(corners: .concentric(minimum: 14), isUniform: true)
        let hasBackdrop = store.settings.background_mode != "none"
        let tintOpacity = max(0.10, min(0.85, store.settings.card_opacity))
        let surfaceTint: Color = colorScheme == .dark
            ? Color(red: 0.09, green: 0.10, blue: 0.14).opacity(tintOpacity)
            : Color(red: 0.99, green: 0.99, blue: 1.00).opacity(tintOpacity)
        let rimColor: Color = highlightBorder?.opacity(0.60)
            ?? (colorScheme == .dark ? Color.white.opacity(0.18) : Color.white.opacity(0.68))

        let base = content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)

        if hasBackdrop {
            base
                .glassEffect(.regular.tint(surfaceTint), in: shape)
                .overlay(shape.stroke(rimColor, lineWidth: 1))
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.24 : 0.09),
                    radius: 10,
                    y: 4
                )
        } else {
            base
                .background(Color(nsColor: .controlBackgroundColor), in: shape)
                .overlay(
                    shape.stroke(
                        highlightBorder?.opacity(0.45) ?? Color.primary.opacity(0.08),
                        lineWidth: 1
                    )
                )
                .shadow(color: Color.black.opacity(0.06), radius: 6, y: 2)
        }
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
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.16), in: Capsule())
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
