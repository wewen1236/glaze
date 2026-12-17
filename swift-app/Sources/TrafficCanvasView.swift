import SwiftUI

/// Fritsch–Carlson (1980) Monotone Piecewise Cubic Hermite Spline.
/// Mathematically guarantees:
/// 1. Strictly increasing X (zero backward S-loops);
/// 2. Zero overshoot above local maxima and zero undershoot below 0 (non-negative).
struct MonotoneHermiteSpline {
    struct Segment {
        let x0: Double
        let y0: Double
        let x1: Double
        let y1: Double
        let m0: Double
        let m1: Double

        var cp1: (x: Double, y: Double) {
            let h = x1 - x0
            return (x0 + h / 3.0, y0 + m0 * h / 3.0)
        }

        var cp2: (x: Double, y: Double) {
            let h = x1 - x0
            return (x1 - h / 3.0, y1 - m1 * h / 3.0)
        }

        func evaluate(t: Double) -> (x: Double, y: Double) {
            let u = min(max(t, 0.0), 1.0)
            let h = x1 - x0
            let u2 = u * u
            let u3 = u2 * u
            let h00 = 2 * u3 - 3 * u2 + 1
            let h10 = u3 - 2 * u2 + u
            let h01 = -2 * u3 + 3 * u2
            let h11 = u3 - u2
            let x = x0 + u * h
            let y = h00 * y0 + h10 * h * m0 + h01 * y1 + h11 * h * m1
            return (x, max(0.0, y))
        }
    }

    let segments: [Segment]

    init(points: [(x: Double, y: Double)]) {
        // Deduplicate & enforce strictly increasing x
        var clean: [(x: Double, y: Double)] = []
        clean.reserveCapacity(points.count)
        for pt in points {
            let clampedY = max(0.0, pt.y)
            if let last = clean.last {
                if pt.x <= last.x + 1e-6 {
                    clean[clean.count - 1] = (last.x, clampedY)
                } else {
                    clean.append((pt.x, clampedY))
                }
            } else {
                clean.append((pt.x, clampedY))
            }
        }

        let n = clean.count
        guard n >= 2 else {
            self.segments = []
            return
        }

        var h = [Double](repeating: 0, count: n - 1)
        var delta = [Double](repeating: 0, count: n - 1)
        for i in 0..<(n - 1) {
            h[i] = clean[i + 1].x - clean[i].x
            delta[i] = (clean[i + 1].y - clean[i].y) / h[i]
        }

        var m = [Double](repeating: 0, count: n)
        m[0] = delta[0]
        m[n - 1] = delta[n - 2]
        if n > 2 {
            for i in 1..<(n - 1) {
                if delta[i - 1] * delta[i] <= 0.0 {
                    // Local extremum or flat plateau: force horizontal tangent (zero overshoot!)
                    m[i] = 0.0
                } else {
                    // Weighted harmonic mean for non-uniform spacing (Brodlie / Fritsch–Butland)
                    let w1 = 2.0 * h[i] + h[i - 1]
                    let w2 = h[i] + 2.0 * h[i - 1]
                    m[i] = (w1 + w2) / (w1 / delta[i - 1] + w2 / delta[i])
                }
            }
        }

        // Enforce Fritsch–Carlson monotonicity constraints on every segment
        for i in 0..<(n - 1) {
            if abs(delta[i]) < 1e-12 {
                m[i] = 0.0
                m[i + 1] = 0.0
            } else {
                let a = m[i] / delta[i]
                let b = m[i + 1] / delta[i]
                if a < 0.0 { m[i] = 0.0 }
                if b < 0.0 { m[i + 1] = 0.0 }
                let a2 = m[i] / delta[i]
                let b2 = m[i + 1] / delta[i]
                let sumSq = a2 * a2 + b2 * b2
                if sumSq > 9.0 {
                    let tau = 3.0 / sqrt(sumSq)
                    m[i] = tau * a2 * delta[i]
                    m[i + 1] = tau * b2 * delta[i]
                }
            }
        }

        var segs: [Segment] = []
        segs.reserveCapacity(n - 1)
        for i in 0..<(n - 1) {
            segs.append(
                Segment(
                    x0: clean[i].x,
                    y0: clean[i].y,
                    x1: clean[i + 1].x,
                    y1: clean[i + 1].y,
                    m0: m[i],
                    m1: m[i + 1]
                )
            )
        }
        self.segments = segs
    }

    func strokePath(in rect: CGRect, xRange: ClosedRange<Double>, maxY: Double) -> Path {
        var path = Path()
        guard let first = segments.first else { return path }
        let spanX = max(xRange.upperBound - xRange.lowerBound, 1e-6)
        let spanY = max(maxY, 1.0)

        func mapPoint(_ x: Double, _ y: Double) -> CGPoint {
            let nx = (x - xRange.lowerBound) / spanX
            let ny = min(max(y / spanY, 0.0), 1.0)
            return CGPoint(
                x: rect.minX + CGFloat(nx) * rect.width,
                y: rect.maxY - CGFloat(ny) * rect.height
            )
        }

        path.move(to: mapPoint(first.x0, first.y0))
        for seg in segments {
            let c1 = seg.cp1
            let c2 = seg.cp2
            path.addCurve(
                to: mapPoint(seg.x1, seg.y1),
                control1: mapPoint(c1.x, c1.y),
                control2: mapPoint(c2.x, c2.y)
            )
        }
        return path
    }
}

private final class DampedCeiling {
    var current: Double = 1024.0
    var lastFrame: Date = .distantPast

    func step(target: Double, now: Date) -> Double {
        let clampedTarget = max(target * 1.18, 1024.0)
        if lastFrame == .distantPast {
            current = clampedTarget
            lastFrame = now
            return current
        }
        let dt = min(max(now.timeIntervalSince(lastFrame), 0.001), 0.1)
        lastFrame = now
        // Fast rise when spike enters, smooth slow settle when spike exits
        let speed = clampedTarget > current ? 12.0 : 2.6
        let factor = 1.0 - exp(-speed * dt)
        current += (clampedTarget - current) * factor
        return max(current, 1024.0)
    }
}

struct TrafficCanvasView: View {
    @Environment(\.colorScheme) private var colorScheme
    let samples: [TrafficSample]
    let isRunning: Bool
    let isWindowVisible: Bool
    let accentColor: Color

    @ViewState private var hoverX: CGFloat? = nil
    @ViewState private var ceiling = DampedCeiling()

    private let windowSeconds: Double = 60.0
    private let rightAxisWidth: CGFloat = 68.0

    private var rawPeak: UInt64 {
        let m = samples.map { max($0.upRate, $0.downRate) }.max() ?? 0
        return max(m, 1024)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow
            ZStack {
                if samples.count < 2 {
                    ContentUnavailableView {
                        Label("暂无实时流量", systemImage: "waveform.path.ecg")
                    } description: {
                        Text(isRunning ? "正在采集亚秒级实时波形…" : "启动代理后显示 60fps 实时上下行波形")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isRunning || !isWindowVisible)) { timeline in
                        let now = timeline.date
                        let maxY = ceiling.step(target: Double(rawPeak), now: now)
                        chartCanvas(now: now, maxY: maxY)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 180, maxHeight: .infinity)
        }
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            Text("实时流量")
                .font(.headline)
                .foregroundStyle(GlassInk.primary(colorScheme))
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Circle().fill(Color.green).frame(width: 6, height: 6)
                    Text("下载").font(.caption.weight(.medium)).foregroundStyle(GlassInk.secondary(colorScheme))
                }
                HStack(spacing: 4) {
                    Circle().fill(Color.blue).frame(width: 6, height: 6)
                    Text("上传").font(.caption.weight(.medium)).foregroundStyle(GlassInk.secondary(colorScheme))
                }
            }
            Spacer()
            if isRunning {
                Text("峰值 \(formatRate(rawPeak)) · 最近 60 秒")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(GlassInk.secondary(colorScheme))
            } else {
                Text("最近 60 秒")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(GlassInk.secondary(colorScheme))
            }
        }
    }

    private func chartCanvas(now: Date, maxY: Double) -> some View {
        let nowSec = now.timeIntervalSince1970
        let startSec = nowSec - windowSeconds
        let xRange = startSec...nowSec

        // Keep points slightly before startSec so left edge stays smoothly anchored
        let relevant = samples.filter { $0.timestamp.timeIntervalSince1970 >= startSec - 2.0 }
        var downPts: [(x: Double, y: Double)] = relevant.map {
            ($0.timestamp.timeIntervalSince1970, Double($0.downRate))
        }
        var upPts: [(x: Double, y: Double)] = relevant.map {
            ($0.timestamp.timeIntervalSince1970, Double($0.upRate))
        }
        if let lastD = downPts.last, lastD.x < nowSec {
            downPts.append((nowSec, lastD.y))
        }
        if let lastU = upPts.last, lastU.x < nowSec {
            upPts.append((nowSec, lastU.y))
        }

        let downSpline = MonotoneHermiteSpline(points: downPts)
        let upSpline = MonotoneHermiteSpline(points: upPts)

        return GeometryReader { geo in
            let plotRect = CGRect(
                x: 2,
                y: 8,
                width: max(10, geo.size.width - rightAxisWidth - 6),
                height: max(10, geo.size.height - 16)
            )

            let hovered: TrafficSample? = {
                guard let hx = hoverX, hx >= plotRect.minX, hx <= plotRect.maxX else { return nil }
                let frac = Double((hx - plotRect.minX) / plotRect.width)
                let targetSec = startSec + frac * windowSeconds
                return relevant.min {
                    abs($0.timestamp.timeIntervalSince1970 - targetSec)
                        < abs($1.timestamp.timeIntervalSince1970 - targetSec)
                }
            }()

            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    // 1. Subtle horizontal gridlines + right Y-axis labels
                    let ticks = [0.0, 1.0 / 3.0, 2.0 / 3.0, 1.0]
                    for frac in ticks {
                        let y = plotRect.maxY - CGFloat(frac) * plotRect.height
                        var grid = Path()
                        grid.move(to: CGPoint(x: plotRect.minX, y: y))
                        grid.addLine(to: CGPoint(x: plotRect.maxX, y: y))
                        ctx.stroke(
                            grid,
                            with: .color(Color.primary.opacity(frac == 0 ? 0.14 : 0.07)),
                            style: StrokeStyle(lineWidth: 1, dash: frac == 0 ? [] : [3, 4])
                        )

                        let labelVal = UInt64(max(0.0, maxY * frac))
                        let txt = Text(formatRate(labelVal))
                            .font(.caption2.weight(.medium).monospacedDigit())
                            .foregroundStyle(GlassInk.secondary(colorScheme))
                        ctx.draw(
                            txt,
                            at: CGPoint(x: size.width - 2, y: y),
                            anchor: .trailing
                        )
                    }

                    // 2. Clip waveforms strictly inside plot bounds
                    ctx.drawLayer { layer in
                        layer.clip(to: Path(plotRect.insetBy(dx: 0, dy: -2)))

                        drawSeries(
                            ctx: &layer,
                            spline: upSpline,
                            rect: plotRect,
                            xRange: xRange,
                            maxY: maxY,
                            color: Color.blue,
                            lineWidth: 1.8,
                            fillTopAlpha: 0.14
                        )
                        drawSeries(
                            ctx: &layer,
                            spline: downSpline,
                            rect: plotRect,
                            xRange: xRange,
                            maxY: maxY,
                            color: Color.green,
                            lineWidth: 2.1,
                            fillTopAlpha: 0.24
                        )

                        // Live right-edge glowing beacons
                        if let lastD = downPts.last {
                            let y = plotRect.maxY - CGFloat(min(max(lastD.y / maxY, 0), 1)) * plotRect.height
                            let pt = CGPoint(x: plotRect.maxX - 1, y: y)
                            layer.fill(
                                Path(ellipseIn: CGRect(x: pt.x - 5, y: pt.y - 5, width: 10, height: 10)),
                                with: .color(Color.green.opacity(0.28))
                            )
                            layer.fill(
                                Path(ellipseIn: CGRect(x: pt.x - 2.6, y: pt.y - 2.6, width: 5.2, height: 5.2)),
                                with: .color(Color.green)
                            )
                        }
                    }

                    // 3. Hover crosshair
                    if let hovered {
                        let frac = (hovered.timestamp.timeIntervalSince1970 - startSec) / windowSeconds
                        if frac >= 0 && frac <= 1 {
                            let x = plotRect.minX + CGFloat(frac) * plotRect.width
                            var vline = Path()
                            vline.move(to: CGPoint(x: x, y: plotRect.minY))
                            vline.addLine(to: CGPoint(x: x, y: plotRect.maxY))
                            ctx.stroke(
                                vline,
                                with: .color(Color.secondary.opacity(0.55)),
                                style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                            )
                        }
                    }
                }

                // Floating Liquid Glass hover readout pill
                if let hovered {
                    let ago = max(0, Int(now.timeIntervalSince(hovered.timestamp)))
                    HStack(spacing: 8) {
                        Text("\(ago)s 前")
                            .foregroundStyle(.secondary)
                        Text("↓ \(formatRate(hovered.downRate))")
                            .foregroundStyle(.green)
                        Text("↑ \(formatRate(hovered.upRate))")
                            .foregroundStyle(.blue)
                    }
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.top, 6)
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

    private func drawSeries(
        ctx: inout GraphicsContext,
        spline: MonotoneHermiteSpline,
        rect: CGRect,
        xRange: ClosedRange<Double>,
        maxY: Double,
        color: Color,
        lineWidth: CGFloat,
        fillTopAlpha: Double
    ) {
        let stroke = spline.strokePath(in: rect, xRange: xRange, maxY: maxY)
        guard !stroke.isEmpty, let first = spline.segments.first, let last = spline.segments.last else {
            return
        }
        let spanX = max(xRange.upperBound - xRange.lowerBound, 1e-6)
        let xStart = rect.minX + CGFloat((first.x0 - xRange.lowerBound) / spanX) * rect.width
        let xEnd = rect.minX + CGFloat((last.x1 - xRange.lowerBound) / spanX) * rect.width

        var area = stroke
        area.addLine(to: CGPoint(x: xEnd, y: rect.maxY))
        area.addLine(to: CGPoint(x: xStart, y: rect.maxY))
        area.closeSubpath()

        ctx.fill(
            area,
            with: .linearGradient(
                Gradient(colors: [color.opacity(fillTopAlpha), color.opacity(0.0)]),
                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                endPoint: CGPoint(x: rect.midX, y: rect.maxY)
            )
        )
        ctx.stroke(
            stroke,
            with: .color(color),
            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
        )
    }
}
