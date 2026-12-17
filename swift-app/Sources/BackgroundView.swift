import AppKit
import ImageIO
import SwiftUI

enum BackgroundPreset: String, CaseIterable, Identifiable {
    case mistBlue = "mist_blue"
    case morningMint = "morning_mint"
    case lavenderSilk = "lavender_silk"
    case warmSand = "warm_sand"
    case deepTwilight = "deep_twilight"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mistBlue: return "极光雾蓝"
        case .morningMint: return "晨曦薄荷"
        case .lavenderSilk: return "莫兰迪薰衣草"
        case .warmSand: return "暖沙微光"
        case .deepTwilight: return "深海暮色"
        }
    }

    func palette(dark: Bool) -> [Color] {
        switch (self, dark) {
        case (.mistBlue, false):
            return [
                Color(red: 0.90, green: 0.94, blue: 0.99),
                Color(red: 0.84, green: 0.91, blue: 0.98),
                Color(red: 0.94, green: 0.95, blue: 0.99),
                Color(red: 0.87, green: 0.95, blue: 0.97),
            ]
        case (.mistBlue, true):
            return [
                Color(red: 0.08, green: 0.11, blue: 0.19),
                Color(red: 0.10, green: 0.16, blue: 0.27),
                Color(red: 0.07, green: 0.09, blue: 0.14),
                Color(red: 0.08, green: 0.17, blue: 0.24),
            ]
        case (.morningMint, false):
            return [
                Color(red: 0.88, green: 0.97, blue: 0.94),
                Color(red: 0.86, green: 0.94, blue: 0.98),
                Color(red: 0.95, green: 0.98, blue: 0.96),
                Color(red: 0.83, green: 0.95, blue: 0.92),
            ]
        case (.morningMint, true):
            return [
                Color(red: 0.06, green: 0.14, blue: 0.15),
                Color(red: 0.07, green: 0.20, blue: 0.20),
                Color(red: 0.07, green: 0.10, blue: 0.14),
                Color(red: 0.08, green: 0.18, blue: 0.22),
            ]
        case (.lavenderSilk, false):
            return [
                Color(red: 0.93, green: 0.91, blue: 0.98),
                Color(red: 0.89, green: 0.91, blue: 0.99),
                Color(red: 0.97, green: 0.94, blue: 0.97),
                Color(red: 0.91, green: 0.88, blue: 0.97),
            ]
        case (.lavenderSilk, true):
            return [
                Color(red: 0.12, green: 0.10, blue: 0.20),
                Color(red: 0.17, green: 0.13, blue: 0.27),
                Color(red: 0.09, green: 0.09, blue: 0.14),
                Color(red: 0.14, green: 0.11, blue: 0.22),
            ]
        case (.warmSand, false):
            return [
                Color(red: 0.98, green: 0.95, blue: 0.90),
                Color(red: 0.96, green: 0.92, blue: 0.88),
                Color(red: 0.99, green: 0.97, blue: 0.94),
                Color(red: 0.95, green: 0.90, blue: 0.86),
            ]
        case (.warmSand, true):
            return [
                Color(red: 0.15, green: 0.12, blue: 0.10),
                Color(red: 0.20, green: 0.15, blue: 0.12),
                Color(red: 0.10, green: 0.09, blue: 0.10),
                Color(red: 0.17, green: 0.13, blue: 0.11),
            ]
        case (.deepTwilight, false):
            return [
                Color(red: 0.86, green: 0.89, blue: 0.97),
                Color(red: 0.82, green: 0.86, blue: 0.96),
                Color(red: 0.91, green: 0.92, blue: 0.98),
                Color(red: 0.80, green: 0.89, blue: 0.95),
            ]
        case (.deepTwilight, true):
            return [
                Color(red: 0.06, green: 0.08, blue: 0.17),
                Color(red: 0.10, green: 0.12, blue: 0.26),
                Color(red: 0.05, green: 0.07, blue: 0.12),
                Color(red: 0.07, green: 0.15, blue: 0.25),
            ]
        }
    }
}

/// Hardware-downsampled ImageIO wallpaper cache so 4K/8K photos are decoded ONCE
/// and never stall 60fps animations.
@MainActor
final class WallpaperCache {
    static let shared = WallpaperCache()

    private var cachedPath: String? = nil
    private var cachedMtime: Date? = nil
    private var cachedImage: NSImage? = nil

    func image(for path: String?) -> NSImage? {
        guard let path, !path.isEmpty else {
            cachedPath = nil
            cachedMtime = nil
            cachedImage = nil
            return nil
        }
        let url = URL(fileURLWithPath: path)
        let mtime = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate]) as? Date
        if cachedPath == path && cachedMtime == mtime, let img = cachedImage {
            return img
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 2560,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) else {
            return nil
        }
        let ns = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        cachedPath = path
        cachedMtime = mtime
        cachedImage = ns
        return ns
    }
}

struct PresetBackdropView: View {
    let preset: BackgroundPreset
    let isDark: Bool

    var body: some View {
        let colors = preset.palette(dark: isDark)
        ZStack {
            LinearGradient(
                colors: [colors[0], colors[2]],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [colors[1].opacity(isDark ? 0.92 : 0.85), .clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 560
            )
            RadialGradient(
                colors: [colors[3].opacity(isDark ? 0.85 : 0.78), .clear],
                center: .bottomLeading,
                startRadius: 20,
                endRadius: 520
            )
        }
    }
}

/// Full-window custom background layer sitting behind both the Liquid Glass sidebar
/// and the detail workspace, with blur + luminance-safe adaptive scrim.
struct AppBackgroundView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        let mode = store.settings.background_mode
        let blur = max(0.0, min(40.0, store.settings.background_blur))
        let scrim = max(0.15, min(0.75, store.settings.background_scrim))

        ZStack {
            if mode == "none" {
                Color(nsColor: .windowBackgroundColor)
            } else if mode == "image",
                      let img = WallpaperCache.shared.image(for: store.settings.background_image)
            {
                GeometryReader { geo in
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .blur(radius: blur)
                        .scaleEffect(blur > 1 ? 1.06 : 1.0)
                }
                scrimOverlay(strength: scrim)
            } else {
                let preset = BackgroundPreset(rawValue: store.settings.background_preset) ?? .mistBlue
                PresetBackdropView(preset: preset, isDark: isDark)
                    .blur(radius: blur * 0.35)
                scrimOverlay(strength: scrim * 0.42)
            }
        }
        .ignoresSafeArea()
    }

    private func scrimOverlay(strength: Double) -> some View {
        let base = isDark
            ? Color(red: 0.06, green: 0.07, blue: 0.10)
            : Color(red: 0.96, green: 0.97, blue: 0.99)
        return base.opacity(strength)
    }
}
