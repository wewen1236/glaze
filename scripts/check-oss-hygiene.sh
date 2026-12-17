#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "==> Running Glaze Open-Source Hygiene Gate..."

FAIL=0

# 1. Scan repository for private/personal strings & hardcoded local home paths.
PATTERN='/Users/[A-Za-z0-9._-]+/|Lightsail|日本住宅|住宅 IP|住宅出口|residential|Rust Clash'
HITS="$(grep -rn -i -E "$PATTERN" \
  --exclude-dir=.git \
  --exclude-dir=target \
  --exclude-dir=dist \
  --exclude-dir=.verify-artifacts \
  --exclude-dir=.build \
  --exclude='check-oss-hygiene.sh' \
  . || true)"

if [[ -n "$HITS" ]]; then
  echo "FAIL: Found prohibited private/personal references:" >&2
  printf '%s\n' "$HITS" >&2
  FAIL=1
else
  echo "OK: Zero private/personal references or hardcoded /Users/... paths."
fi

# 2. Verify macOS 26 toolbar single-layer Liquid Glass capsule invariant:
#    - Custom .glassEffect(...) capsules inside ToolbarItem MUST pair with .sharedBackgroundVisibility(.hidden)
#      so the outer system toolbar platter never double-wraps the inner capsule.
if python3 - swift-app/Sources/MainView.swift <<'PY'
import re, sys
src = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r'\.toolbar\s*\{(.*?)\n\s{32}\}', src, re.S)
if not m:
    print("FAIL: .toolbar block not found in MainView.swift", file=sys.stderr)
    sys.exit(1)
block = m.group(1)
items = len(re.findall(r'ToolbarItem\s*\(', block))
hidden = len(re.findall(r'\.sharedBackgroundVisibility\(\.hidden\)', block))
if items == 0 or items != hidden:
    print(f"FAIL: ToolbarItem count ({items}) != .sharedBackgroundVisibility(.hidden) count ({hidden})", file=sys.stderr)
    sys.exit(1)
if ".glassEffect(.regular" not in src:
    print("FAIL: single-layer .glassEffect capsule missing in MainView.swift", file=sys.stderr)
    sys.exit(1)
print(f"OK: Toolbar single-layer Liquid Glass capsule invariant verified ({items} items, zero outer platter overlap).")
PY
then
  :
else
  FAIL=1
fi

# 3. Verify Apple Music typography floor (zero cramped 10pt .caption2 in SwiftUI views).
TINY_FONTS="$(grep -rn '\.font(\.caption2' swift-app/Sources/ || true)"
if [[ -n "$TINY_FONTS" ]]; then
  echo "FAIL: Found cramped 10pt .caption2 font in SwiftUI views:" >&2
  printf '%s\n' "$TINY_FONTS" >&2
  FAIL=1
else
  echo "OK: Apple Music typography floor verified (zero .caption2 in main views)."
fi

if [[ "$FAIL" -ne 0 ]]; then
  echo "==> OSS Hygiene Gate FAILED." >&2
  exit 1
fi

echo "==> OSS Hygiene Gate PASSED."
