#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/test_main.swift" <<'SWIFT'
import Foundation
import SwiftUI

@main
enum TrafficAndRateInvariantTest {
    static func main() {
        // 1. Codex eased polyline invariants: strictly increasing X, zero overshoot, zero negative dips
        let rawY: [Double] = [0, 3100, 0, 0, 0, 57700, 1200, 0, 6200, 0, 3400, 0, 2800, 0, 18200, 14100, 0, 900, 0]
        let nowSec: Double = 1000.0
        let samples: [(t: Double, value: Double)] = rawY.enumerated().map {
            (nowSec - Double(rawY.count - 1 - $0.offset) * 0.25, $0.element)
        }
        let maxRawY = rawY.max() ?? 0
        let pts = CodexTrafficSeries.buildEasedPoints(samples: samples, nowSec: nowSec, windowSeconds: 60.0)
        precondition(pts.count >= 2, "expected eased points")

        var prevX = -Double.infinity
        for pt in pts {
            precondition(pt.x > prevX, "Backward X detected: \(pt.x) <= \(prevX)")
            precondition(pt.y >= -1e-9, "Negative dip detected: y=\(pt.y)")
            precondition(pt.y <= maxRawY + 1e-6, "Peak overshoot detected: y=\(pt.y) > max=\(maxRawY)")
            prevX = pt.x
        }

        // 2. SmoothRateFilter invariants: 95% rise < 0.35s, crisp zero-snap < 0.70s, 0 boundary unit flips
        let filter = SmoothRateFilter()
        let burst = 57.7 * 1024.0
        var rise95 = -1.0
        var zeroSnap = -1.0
        for frame in 1...120 {
            let t = Double(frame) / 60.0
            let target = t <= 1.0 ? burst : 0.0
            let v = filter.step(target: target, dt: 1.0 / 60.0)
            precondition(v >= 0 && v <= burst + 1e-3, "rate filter out of bounds: \(v)")
            if rise95 < 0 && v >= burst * 0.95 { rise95 = t }
            if t > 1.0 && zeroSnap < 0 && v == 0.0 { zeroSnap = t - 1.0 }
        }
        precondition(rise95 > 0 && rise95 < 0.35, "rise too slow: \(rise95)s")
        precondition(zeroSnap > 0 && zeroSnap < 0.70, "zero snap too slow: \(zeroSnap)s")

        let hyst = SmoothRateFilter()
        var flips = 0
        var prevUnit = 0
        for tick in 0..<20 {
            let target = (tick % 2 == 0) ? 980.0 : 1050.0
            for _ in 0..<15 { _ = hyst.step(target: target, dt: 1.0 / 60.0) }
            if tick > 0 && hyst.unitIndex != prevUnit { flips += 1 }
            prevUnit = hyst.unitIndex
        }
        precondition(flips == 0, "unit hysteresis failed: \(flips) flips")

        // 3. 240-point 60fps performance budget (< 0.5ms/frame)
        let benchSamples: [(t: Double, value: Double)] = (0..<240).map { i in
            (nowSec - Double(239 - i) * 0.25, Double((i * 7919) % 48000))
        }
        let t0 = CFAbsoluteTimeGetCurrent()
        for _ in 0..<60 {
            _ = CodexTrafficSeries.buildEasedPoints(samples: benchSamples, nowSec: nowSec, windowSeconds: 60.0)
        }
        let perFrameMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0 / 60.0
        precondition(perFrameMs < 0.5, "chart compute too slow: \(perFrameMs)ms/frame")

        print(String(format: "CHART_AND_RATE_INVARIANTS=OK pts=%d rise95=%.3fs zeroSnap=%.3fs unitFlips=%d perFrame=%.4fms",
                     pts.count, rise95, zeroSnap, flips, perFrameMs))
    }
}
SWIFT

swiftc \
  -target arm64-apple-macosx26.0 \
  -O \
  -parse-as-library \
  -import-objc-header rust-core/include/glaze_core.h \
  swift-app/Sources/Theme.swift \
  swift-app/Sources/BackgroundView.swift \
  swift-app/Sources/Bridge.swift \
  swift-app/Sources/TrafficCanvasView.swift \
  "$tmp/test_main.swift" \
  rust-core/target/release/libglaze_core.a \
  -framework SwiftUI \
  -framework AppKit \
  -framework ServiceManagement \
  -framework ImageIO \
  -framework Security \
  -framework SystemConfiguration \
  -framework CoreFoundation \
  -liconv \
  -lresolv \
  -o "$tmp/traffic-test"

"$tmp/traffic-test"
