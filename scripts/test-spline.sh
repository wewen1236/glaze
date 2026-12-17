#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/test_main.swift" <<'SWIFT'
import Foundation
import SwiftUI

@main
enum SplineInvariantTest {
    static func main() {
        // Real spiky impulse series reproducing the screenshot's peaks (23.4 KiB/s, 6.2 KiB/s, 18.2 KiB/s)
        let rawY: [Double] = [0, 3100, 0, 0, 0, 23400, 1200, 0, 6200, 0, 3400, 0, 2800, 0, 18200, 14100, 0, 900, 0]
        let pts: [(x: Double, y: Double)] = rawY.enumerated().map { (Double($0.offset) * 0.25, $0.element) }
        let maxRawY = rawY.max() ?? 0
        let spline = MonotoneHermiteSpline(points: pts)
        precondition(spline.segments.count == pts.count - 1, "segment count mismatch")

        var prevX = -Double.infinity
        var evalCount = 0
        for seg in spline.segments {
            for step in 0...50 {
                let t = Double(step) / 50.0
                let (x, y) = seg.evaluate(t: t)
                if step > 0 {
                    precondition(x > prevX, "Backward X loop detected: \(x) <= \(prevX)")
                }
                precondition(y >= -1e-9, "Negative dip detected: y=\(y)")
                precondition(y <= maxRawY + 1e-6, "Peak overshoot detected: y=\(y) > max=\(maxRawY)")
                prevX = x
                evalCount += 1
            }
        }

        // Benchmark 240-point spline build + path generation (60s @ 4 Hz)
        var benchPts: [(x: Double, y: Double)] = []
        benchPts.reserveCapacity(240)
        for i in 0..<240 {
            let x = Double(i) * 0.25
            let y: Double = (i % 17 == 0) ? 48000.0 : Double((i * 7919) % 4000)
            benchPts.append((x, y))
        }
        let t0 = CFAbsoluteTimeGetCurrent()
        let rect = CGRect(x: 0, y: 0, width: 700, height: 220)
        for _ in 0..<60 {
            let s = MonotoneHermiteSpline(points: benchPts)
            _ = s.strokePath(in: rect, xRange: 0...60, maxY: 56000)
        }
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        let perFrameMs = elapsedMs / 60.0
        precondition(perFrameMs < 5.0, "Spline render too slow: \(perFrameMs) ms/frame")

        print(String(format: "SPLINE_INVARIANTS=OK evaluated=%d max_y=%.1f per_frame=%.3fms", evalCount, maxRawY, perFrameMs))
    }
}
SWIFT

swiftc \
  -target arm64-apple-macosx26.0 \
  -O \
  -parse-as-library \
  -import-objc-header rust-core/include/verge_core.h \
  swift-app/Sources/Theme.swift \
  swift-app/Sources/BackgroundView.swift \
  swift-app/Sources/Bridge.swift \
  swift-app/Sources/TrafficCanvasView.swift \
  "$tmp/test_main.swift" \
  rust-core/target/release/libverge_core.a \
  -framework SwiftUI \
  -framework AppKit \
  -framework ServiceManagement \
  -framework ImageIO \
  -framework Security \
  -framework SystemConfiguration \
  -framework CoreFoundation \
  -liconv \
  -lresolv \
  -o "$tmp/spline-test"

"$tmp/spline-test"
