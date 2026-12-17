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

/// Apple Music macOS-calibrated semantic typography scale (zero cramped 10pt text in main views).
enum GlazeType {
    static let heroMetric = Font.system(size: 22, weight: .bold)
    static let statusTitle = Font.system(size: 19, weight: .semibold)
    static let sheetTitle = Font.system(size: 18, weight: .bold)
    static let cardTitle = Font.system(size: 15.5, weight: .semibold)
    static let sidebarItem = Font.system(size: 14, weight: .medium)
    static let toolbarLabel = Font.system(size: 13.5, weight: .semibold)
    static let toolbarInactive = Font.system(size: 13.5, weight: .medium)
    static let body = Font.system(size: 13.5, weight: .regular)
    static let bodyMedium = Font.system(size: 13.5, weight: .medium)
    static let bodySemibold = Font.system(size: 13.5, weight: .semibold)
    static let secondary = Font.system(size: 12.5, weight: .medium)
    static let secondaryRegular = Font.system(size: 12.5, weight: .regular)
    static let badge = Font.system(size: 11.5, weight: .semibold)
    static let mono = Font.system(size: 13, weight: .medium, design: .monospaced)
    static let monoSecondary = Font.system(size: 12.5, weight: .medium, design: .monospaced)
    static let monoLog = Font.system(size: 12.5, weight: .regular, design: .monospaced)
}

/// Glaze signature Glacier Blue (download) + Aurora Cyan (upload) chart palette,
/// tuned for high legibility on Light, Dark, and Liquid Glass surfaces.
enum GlazeChartPalette {
    static func download(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.24, green: 0.65, blue: 1.00)
            : Color(red: 0.04, green: 0.45, blue: 0.94)
    }

    static func upload(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.20, green: 0.88, blue: 0.84)
            : Color(red: 0.02, green: 0.64, blue: 0.72)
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
            .font(GlazeType.badge)
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, 9)
            .padding(.vertical, 3.5)
            .background(tint.opacity(0.15), in: Capsule())
    }
}

/// 60fps exponential damping + 12% unit-hysteresis filter for live transfer rates:
/// eliminates stiff 250ms teleporting, stops B/s <-> KiB/s flicker, and snaps cleanly to 0.0 B/s.
final class SmoothRateFilter {
    var displayed: Double = 0
    var unitIndex: Int = 0
    var recentPeak: Double = 0
    var lastFrame: Date = .distantPast

    private static let unitDivisors: [Double] = [
        1.0,
        1024.0,
        1024.0 * 1024.0,
        1024.0 * 1024.0 * 1024.0,
        1024.0 * 1024.0 * 1024.0 * 1024.0,
    ]
    private static let unitLabels: [String] = ["B/s", "KiB/s", "MiB/s", "GiB/s", "TiB/s"]

    func isSettled(target: Double) -> Bool {
        if target <= 0.5 {
            return displayed == 0
        }
        return abs(displayed - target) <= max(1.0, target * 0.002)
    }

    @discardableResult
    func step(target: Double, now: Date) -> Double {
        let dt: Double
        if lastFrame == .distantPast {
            dt = 1.0 / 60.0
        } else {
            dt = min(max(now.timeIntervalSince(lastFrame), 0.001), 0.08)
        }
        lastFrame = now
        return step(target: target, dt: dt)
    }

    @discardableResult
    func step(target: Double, dt: Double) -> Double {
        let clampedTarget = max(0.0, target)
        if clampedTarget > recentPeak {
            recentPeak = clampedTarget
        }
        if clampedTarget <= 0.5 {
            // Smooth brisk decay with crisp zero snap (~0.55s even from high bursts)
            let decayTau = displayed > 256.0 ? 0.11 : 0.06
            let alpha = 1.0 - exp(-dt / decayTau)
            displayed += (0.0 - displayed) * alpha
            let snapFloor = max(24.0, recentPeak * 0.004)
            if displayed < snapFloor {
                displayed = 0.0
                recentPeak = 0.0
                unitIndex = 0
                return 0.0
            }
        } else {
            let tau = clampedTarget > displayed ? 0.095 : 0.125
            let alpha = 1.0 - exp(-dt / tau)
            displayed += (clampedTarget - displayed) * alpha
            if abs(displayed - clampedTarget) <= max(0.5, clampedTarget * 0.0015) {
                displayed = clampedTarget
            }
        }

        // 12% unit hysteresis deadband eliminates boundary flicker
        while unitIndex < Self.unitDivisors.count - 1
            && displayed >= Self.unitDivisors[unitIndex + 1] * 1.06
        {
            unitIndex += 1
        }
        while unitIndex > 0 && displayed < Self.unitDivisors[unitIndex] * 0.88 {
            unitIndex -= 1
        }
        return displayed
    }

    func formatted() -> String {
        let val = displayed / Self.unitDivisors[unitIndex]
        return String(format: "%.1f %@", val, Self.unitLabels[unitIndex])
    }
}

/// Silky 60fps damped rate text view that automatically pauses its TimelineView
/// whenever settled or hidden (zero idle CPU).
struct SmoothRateText: View {
    let targetBytesPerSec: UInt64
    let isActive: Bool
    let font: Font
    let color: Color

    @ViewState private var filter = SmoothRateFilter()

    var body: some View {
        let target = Double(targetBytesPerSec)
        let needsTick = isActive && !filter.isSettled(target: target)
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !needsTick)) { ctx in
            let _ = filter.step(target: target, now: ctx.date)
            Text(filter.formatted())
                .font(font)
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .onChange(of: targetBytesPerSec) { _, newVal in
            if !isActive {
                filter.displayed = Double(newVal)
                filter.lastFrame = .distantPast
            }
        }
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
