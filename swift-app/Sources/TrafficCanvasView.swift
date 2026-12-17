import SwiftUI

/// Codex-style crisp eased polyline builder:
/// - Newly arriving samples ease in smoothly over 0.28s via cubic ease-out `1 - (1 - phase)^3`
/// - Settled segments stay razor-sharp straight polylines (zero overshoot, zero backward loops, zero negative dips).
struct CodexTrafficSeries {
    struct Point {
        let x: Double
        let y: Double
    }

    static let easeDuration: Double = 0.28

    /// Compute normalized eased points in chart space (`x` in `startSec...nowSec`, `y >= 0`).
    static func buildEasedPoints(
        samples: [(t: Double, value: Double)],
        nowSec: Double,
        windowSeconds: Double
    ) -> [Point] {
        let startSec = nowSec - windowSeconds
        var out: [Point] = []
        out.reserveCapacity(samples.count + 1)
        for sample in samples where sample.t >= startSec - 2.0 {
            let targetY = max(0.0, sample.value)
            let age = max(0.0, nowSec - sample.t)
            let phase = min(age / easeDuration, 1.0)
            let ease = 1.0 - pow(1.0 - phase, 3.0)
            let prevY = out.last?.y ?? 0.0
            let easedY = max(0.0, prevY + (targetY - prevY) * ease)
            if let last = out.last, sample.t <= last.x + 1e-6 {
                out[out.count - 1] = Point(x: last.x, y: easedY)
            } else {
                out.append(Point(x: sample.t, y: easedY))
            }
        }
        if let last = out.last, last.x < nowSec {
            out.append(Point(x: nowSec, y: last.y))
        }
        return out
    }
}

private final class DampedPeakScale {
    var current: Double = 1024.0
    var lastFrame: Date = .distantPast

    func step(target: Double, now: Date) -> Double {
        let clamped = max(target * 1.12, 1024.0)
        if lastFrame == .distantPast {
            current = clamped
            lastFrame = now
            return current
        }
        let dt = min(max(now.timeIntervalSince(lastFrame), 0.001), 0.08)
        lastFrame = now
        // Matches Codex's 0.32s smooth scale transition
        let tau = clamped > current ? 0.14 : 0.32
        let alpha = 1.0 - exp(-dt / tau)
        current += (clamped - current) * alpha
        return max(current, 1024.0)
    }
}

struct TrafficCanvasView: View {
    @Environment(\.colorScheme) private var colorScheme
    let samples: [TrafficSample]
    let totalDownload: UInt64
    let totalUpload: UInt64
    let isRunning: Bool
    let isWindowVisible: Bool

    @ViewState private var hoverX: CGFloat? = nil
    @ViewState private var peakScale = DampedPeakScale()

    private let windowSeconds: Double = 60.0

    private var rawPeak: UInt64 {
        let m = samples.map { max($0.upRate, $0.downRate) }.max() ?? 0
        return max(m, 1024)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow
            ZStack {
                if !isRunning {
                    VStack(spacing: 10) {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 28, weight: .medium))
                            .foregroundStyle(GlassInk.muted(colorScheme))
                        Text("启动代理后显示实时流量")
                            .font(GlazeType.bodyMedium)
                            .foregroundStyle(GlassInk.secondary(colorScheme))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isRunning || !isWindowVisible)) { timeline in
                        let now = timeline.date
                        let scale = peakScale.step(target: Double(rawPeak), now: now)
                        chartCanvas(now: now, scale: scale)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 190, maxHeight: .infinity)
            footerRow
        }
    }

    private var headerRow: some View {
        let downColor = GlazeChartPalette.download(colorScheme)
        let upColor = GlazeChartPalette.upload(colorScheme)
        return HStack(spacing: 14) {
            Text("实时流量")
                .font(GlazeType.cardTitle)
                .foregroundStyle(GlassInk.primary(colorScheme))
            HStack(spacing: 12) {
                HStack(spacing: 5) {
                    Circle().fill(downColor).frame(width: 7, height: 7)
                    Text("下载")
                        .font(GlazeType.secondary)
                        .foregroundStyle(GlassInk.secondary(colorScheme))
                }
                HStack(spacing: 5) {
                    Circle().fill(upColor).frame(width: 7, height: 7)
                    Text("上传")
                        .font(GlazeType.secondary)
                        .foregroundStyle(GlassInk.secondary(colorScheme))
                }
            }
            Spacer()
            if isRunning {
                Text("峰值 \(formatRate(rawPeak))")
                    .font(GlazeType.secondary)
                    .monospacedDigit()
                    .foregroundStyle(GlassInk.secondary(colorScheme))
            }
        }
    }

    private var footerRow: some View {
        HStack {
            Text("累计下载 \(formatBytes(totalDownload))   ·   累计上传 \(formatBytes(totalUpload))")
                .font(GlazeType.secondary)
                .monospacedDigit()
                .foregroundStyle(GlassInk.muted(colorScheme))
            Spacer()
            Text("最近 60 秒")
                .font(GlazeType.secondary)
                .foregroundStyle(GlassInk.muted(colorScheme))
        }
    }

    private func chartCanvas(now: Date, scale: Double) -> some View {
        let nowSec = now.timeIntervalSince1970
        let startSec = nowSec - windowSeconds
        let downColor = GlazeChartPalette.download(colorScheme)
        let upColor = GlazeChartPalette.upload(colorScheme)

        let downSamples = samples.map { ($0.timestamp.timeIntervalSince1970, Double($0.downRate)) }
        let upSamples = samples.map { ($0.timestamp.timeIntervalSince1970, Double($0.upRate)) }
        let downPts = CodexTrafficSeries.buildEasedPoints(samples: downSamples, nowSec: nowSec, windowSeconds: windowSeconds)
        let upPts = CodexTrafficSeries.buildEasedPoints(samples: upSamples, nowSec: nowSec, windowSeconds: windowSeconds)

        return GeometryReader { geo in
            let plotRect = CGRect(
                x: 2,
                y: 6,
                width: max(12, geo.size.width - 6),
                height: max(12, geo.size.height - 12)
            )

            let mapX: (Double) -> CGFloat = { t in
                let frac = (t - startSec) / windowSeconds
                return plotRect.minX + CGFloat(frac) * plotRect.width
            }
            let mapY: (Double) -> CGFloat = { val in
                let frac = min(max(val / scale, 0.0), 1.0)
                return plotRect.maxY - 3.0 - CGFloat(frac) * (plotRect.height - 10.0)
            }

            let hovered: TrafficSample? = {
                guard let hx = hoverX, hx >= plotRect.minX, hx <= plotRect.maxX else { return nil }
                let closest = samples.min {
                    abs(mapX($0.timestamp.timeIntervalSince1970) - hx)
                        < abs(mapX($1.timestamp.timeIntervalSince1970) - hx)
                }
                guard let closest else { return nil }
                let dist = abs(mapX(closest.timestamp.timeIntervalSince1970) - hx)
                return dist < plotRect.width / 24.0 ? closest : nil
            }()

            ZStack(alignment: .bottomLeading) {
                Canvas { ctx, _ in
                    // 1. Codex-style subtle horizontal + vertical gridlines
                    let gridColor = colorScheme == .dark
                        ? Color.white.opacity(0.08)
                        : Color.black.opacity(0.07)
                    let baseLineColor = colorScheme == .dark
                        ? Color.white.opacity(0.14)
                        : Color.black.opacity(0.12)

                    for row in 0...4 {
                        let y = plotRect.minY + CGFloat(row) * plotRect.height / 4.0
                        var line = Path()
                        line.move(to: CGPoint(x: plotRect.minX, y: y))
                        line.addLine(to: CGPoint(x: plotRect.maxX, y: y))
                        ctx.stroke(line, with: .color(row == 4 ? baseLineColor : gridColor), lineWidth: 1)
                    }
                    for col in 1...5 {
                        let x = plotRect.minX + CGFloat(col) * plotRect.width / 6.0
                        var vline = Path()
                        vline.move(to: CGPoint(x: x, y: plotRect.minY))
                        vline.addLine(to: CGPoint(x: x, y: plotRect.maxY))
                        ctx.stroke(vline, with: .color(gridColor), lineWidth: 1)
                    }

                    // 2. Clipped Codex-style polyline + per-vertex peak-hugging vertical gradient strip + luminous tip dots
                    ctx.drawLayer { layer in
                        layer.clip(to: Path(plotRect.insetBy(dx: -1, dy: -4)))

                        drawCodexSeries(
                            ctx: &layer,
                            points: upPts,
                            plotRect: plotRect,
                            mapX: mapX,
                            mapY: mapY,
                            color: upColor,
                            fillAlpha: colorScheme == .dark ? 0.28 : 0.20
                        )
                        drawCodexSeries(
                            ctx: &layer,
                            points: downPts,
                            plotRect: plotRect,
                            mapX: mapX,
                            mapY: mapY,
                            color: downColor,
                            fillAlpha: colorScheme == .dark ? 0.34 : 0.24
                        )
                    }

                    // 3. Crisp vertical hover crosshair
                    if let hovered {
                        let x = mapX(hovered.timestamp.timeIntervalSince1970)
                        if x >= plotRect.minX && x <= plotRect.maxX {
                            var vline = Path()
                            vline.move(to: CGPoint(x: x, y: plotRect.minY))
                            vline.addLine(to: CGPoint(x: x, y: plotRect.maxY))
                            ctx.stroke(
                                vline,
                                with: .color(GlassInk.secondary(colorScheme).opacity(0.65)),
                                lineWidth: 1.0
                            )
                        }
                    }
                }

                // Floating Liquid Glass hover readout pill (positioned bottom-left like Codex)
                if let hovered {
                    let ago = max(0, Int(now.timeIntervalSince(hovered.timestamp)))
                    HStack(spacing: 10) {
                        Text("\(ago) 秒前")
                            .foregroundStyle(GlassInk.secondary(colorScheme))
                        Text("↓ \(formatRate(hovered.downRate))")
                            .foregroundStyle(downColor)
                        Text("↑ \(formatRate(hovered.upRate))")
                            .foregroundStyle(upColor)
                    }
                    .font(GlazeType.secondary)
                    .monospacedDigit()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.bottom, 8)
                    .padding(.leading, 8)
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let loc):
                    hoverX = loc.x
                case .ended:
                    hoverX = nil
                }
            }
        }
    }

    /// Reproduces Codex's crisp polyline + per-segment peak-hugging vertical gradient (`strip`) + luminous tip dot.
    private func drawCodexSeries(
        ctx: inout GraphicsContext,
        points: [CodexTrafficSeries.Point],
        plotRect: CGRect,
        mapX: (Double) -> CGFloat,
        mapY: (Double) -> CGFloat,
        color: Color,
        fillAlpha: Double
    ) {
        guard points.count >= 2 else { return }
        let cgPts = points.map { CGPoint(x: mapX($0.x), y: mapY($0.y)) }
        let floorY = plotRect.maxY - 1.0

        // Per-segment vertical gradient strip hugging each local peak height
        for i in 0..<(cgPts.count - 1) {
            let a = cgPts[i]
            let b = cgPts[i + 1]
            let topY = min(a.y, b.y)
            if floorY - topY < 0.5 { continue }
            var quad = Path()
            quad.move(to: a)
            quad.addLine(to: b)
            quad.addLine(to: CGPoint(x: b.x, y: floorY))
            quad.addLine(to: CGPoint(x: a.x, y: floorY))
            quad.closeSubpath()
            ctx.fill(
                quad,
                with: .linearGradient(
                    Gradient(colors: [color.opacity(fillAlpha), color.opacity(0.0)]),
                    startPoint: CGPoint(x: (a.x + b.x) * 0.5, y: topY),
                    endPoint: CGPoint(x: (a.x + b.x) * 0.5, y: floorY)
                )
            )
        }

        // Crisp 2.0pt straight-segment polyline
        var stroke = Path()
        stroke.move(to: cgPts[0])
        for pt in cgPts.dropFirst() {
            stroke.addLine(to: pt)
        }
        ctx.stroke(
            stroke,
            with: .color(color),
            style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
        )

        // Luminous right-edge tip dot (both download and upload!)
        if let tip = cgPts.last {
            ctx.fill(
                Path(ellipseIn: CGRect(x: tip.x - 6.0, y: tip.y - 6.0, width: 12.0, height: 12.0)),
                with: .color(color.opacity(0.24))
            )
            ctx.fill(
                Path(ellipseIn: CGRect(x: tip.x - 2.8, y: tip.y - 2.8, width: 5.6, height: 5.6)),
                with: .color(color)
            )
        }
    }
}
