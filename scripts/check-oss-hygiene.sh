#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "==> Running Verge Glass Open-Source Hygiene Gate..."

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

# 2. Verify macOS 26 toolbar single-layer invariant (no nested .glassEffect inside ToolbarItem).
if ! grep -q "sharedBackgroundVisibility(.hidden)" swift-app/Sources/MainView.swift; then
  echo "FAIL: MainView.swift missing .sharedBackgroundVisibility(.hidden) on ToolbarItem." >&2
  FAIL=1
elif python3 - swift-app/Sources/MainView.swift <<'PY'
import re, sys
src = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r'\.toolbar\s*\{(.*?)\n\s*\}', src, re.S)
if not m:
    print("FAIL: .toolbar block not found in MainView.swift", file=sys.stderr)
    sys.exit(1)
block = m.group(1)
if ".glassEffect(" in block or "pageTitleGlassCapsule" in src:
    print("FAIL: nested .glassEffect or legacy title capsule detected in MainView.swift toolbar", file=sys.stderr)
    sys.exit(1)
print("OK: Toolbar single-layer Liquid Glass invariant verified.")
PY
then
  :
else
  FAIL=1
fi

if [[ "$FAIL" -ne 0 ]]; then
  echo "==> OSS Hygiene Gate FAILED." >&2
  exit 1
fi

echo "==> OSS Hygiene Gate PASSED."
