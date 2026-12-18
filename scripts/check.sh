#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LINT_ONLY=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --lint-only)
      LINT_ONLY=1
      shift
      ;;
    --root)
      ROOT="$(cd "$2" && pwd)"
      shift 2
      ;;
    *)
      echo "usage: $0 [--lint-only] [--root <dir>]" >&2
      exit 2
      ;;
  esac
done

echo "==> Running Glaze unified repo check (root: $ROOT)..."

python3 - "$ROOT" <<'PY'
import datetime
import os
import re
import sys

root = sys.argv[1]
today = datetime.date.today()
errors = []

ALLOW_RE = re.compile(
    r'glaze-lint:allow\((?P<rule>[a-z0-9-]+)\)\s+reason="(?P<reason>[^"]+)"\s+expires=(?P<exp>\d{4}-\d{2}-\d{2})\s+approved=(?P<who>\S+)'
)

def has_valid_exception(line: str, rule: str, path: str, lineno: int) -> bool:
    if f"glaze-lint:allow({rule})" not in line:
        return False
    m = ALLOW_RE.search(line)
    if not m or m.group("rule") != rule:
        errors.append(
            f"[{rule}] {path}:{lineno}: malformed exception; expected: "
            f'glaze-lint:allow({rule}) reason="..." expires=YYYY-MM-DD approved=<human>'
        )
        return False
    exp = datetime.date.fromisoformat(m.group("exp"))
    if exp < today:
        errors.append(
            f"[{rule}] {path}:{lineno}: exception expired on {exp} (approved by {m.group('who')}); remove workaround or renew."
        )
        return False
    return True

def iter_files(base: str, skip_dirs: set[str], exts=None):
    for dirpath, dirnames, filenames in os.walk(base):
        dirnames[:] = [d for d in dirnames if d not in skip_dirs]
        for fname in filenames:
            if exts and not any(fname.endswith(e) for e in exts):
                continue
            full = os.path.join(dirpath, fname)
            rel = os.path.relpath(full, root)
            yield rel, full

# 1. no-private-strings
private_re = re.compile(r'/Users/[A-Za-z0-9._-]+/|Lightsail|日本住宅|Rust Clash', re.IGNORECASE)
skip_dirs = {".git", "target", "dist", ".verify-artifacts", ".build"}
skip_files = {"scripts/check.sh", "scripts/check-oss-hygiene.sh", "AGENTS.md"}
for rel, full in iter_files(root, skip_dirs):
    if rel in skip_files:
        continue
    try:
        text = open(full, encoding="utf-8").read()
    except (UnicodeDecodeError, OSError):
        continue
    for lineno, line in enumerate(text.splitlines(), 1):
        if private_re.search(line) and not has_valid_exception(line, "no-private-strings", rel, lineno):
            errors.append(
                f"[no-private-strings] {rel}:{lineno}: prohibited private/personal string or local /Users path.\n"
                f"  Fix: resolve runtime data via GLAZE_DATA_DIR or ~/Library/Application Support/Glaze (see rust-core/src/config.rs)."
            )

# 2. single-version-source
cargo_toml_path = os.path.join(root, "rust-core/Cargo.toml")
cargo_lock_path = os.path.join(root, "rust-core/Cargo.lock")
build_sh_path = os.path.join(root, "scripts/build-app.sh")
if os.path.isfile(cargo_toml_path):
    toml_text = open(cargo_toml_path, encoding="utf-8").read()
    m_ver = re.search(r'(?m)^version\s*=\s*"([^"]+)"', toml_text)
    pkg_ver = m_ver.group(1) if m_ver else None
    if pkg_ver and os.path.isfile(cargo_lock_path):
        lock_text = open(cargo_lock_path, encoding="utf-8").read()
        m_lock = re.search(r'name = "glaze_core"\nversion = "([^"]+)"', lock_text)
        if m_lock and m_lock.group(1) != pkg_ver:
            errors.append(
                f"[single-version-source] rust-core/Cargo.lock has glaze_core {m_lock.group(1)} != rust-core/Cargo.toml {pkg_ver}.\n"
                f"  Fix: run `cargo check --offline` inside rust-core/ to sync Cargo.lock with Cargo.toml."
            )
if os.path.isfile(build_sh_path):
    for lineno, line in enumerate(open(build_sh_path, encoding="utf-8").read().splitlines(), 1):
        if re.search(r'<key>CFBundleShortVersionString</key><string>\d+\.\d+', line):
            if not has_valid_exception(line, "single-version-source", "scripts/build-app.sh", lineno):
                errors.append(
                    f"[single-version-source] scripts/build-app.sh:{lineno}: hardcoded CFBundleShortVersionString.\n"
                    f"  Fix: derive APP_VERSION from rust-core/Cargo.toml instead of hardcoding a literal version."
                )

# SwiftUI static checks
swift_dir = os.path.join(root, "swift-app/Sources")
if os.path.isdir(swift_dir):
    for rel, full in iter_files(swift_dir, set(), exts=(".swift",)):
        lines = open(full, encoding="utf-8").read().splitlines()
        for lineno, line in enumerate(lines, 1):
            stripped = line.lstrip()
            if stripped.startswith("//"):
                continue

            # 3. no-raw-state-macro
            if re.search(r'(?<!\w)@State\b', line):
                if not has_valid_exception(line, "no-raw-state-macro", rel, lineno):
                    errors.append(
                        f"[no-raw-state-macro] {rel}:{lineno}: raw `@State` breaks CommandLineTools swiftc (missing SwiftUIMacros).\n"
                        f"  Fix: use `@ViewState` (typealias defined in swift-app/Sources/Theme.swift)."
                    )

            # 4. no-keyed-numeric-text
            if re.search(r'\.contentTransition\(\s*\.numericText\s*\(\s*value:', line):
                if not has_valid_exception(line, "no-keyed-numeric-text", rel, lineno):
                    errors.append(
                        f"[no-keyed-numeric-text] {rel}:{lineno}: keyed `.contentTransition(.numericText(value:))` grows RB::Transition cache unboundedly.\n"
                        f"  Fix: use `.contentTransition(.numericText())` (see SmoothRateText in swift-app/Sources/Theme.swift)."
                    )

            # 5. bounded-timeline-cadence
            if "TimelineView(" in line:
                window = "\n".join(lines[lineno - 1 : min(len(lines), lineno + 3)])
                bad_cadence = "paused:" not in window or "minimumInterval:" not in window
                m_div = re.search(r'minimumInterval:\s*1(?:\.0)?\s*/\s*(\d+(?:\.\d+)?)', window)
                m_lit = re.search(r'minimumInterval:\s*(0?\.\d+)', window)
                if m_div and float(m_div.group(1)) > 30.0:
                    bad_cadence = True
                elif m_lit and float(m_lit.group(1)) < (1.0 / 30.5):
                    bad_cadence = True
                if bad_cadence:
                    if not has_valid_exception(line, "bounded-timeline-cadence", rel, lineno):
                        errors.append(
                            f"[bounded-timeline-cadence] {rel}:{lineno}: TimelineView must gate execution (`paused:`) and cap cadence at <= 30fps (`minimumInterval: 1.0 / 30.0`).\n"
                            f"  Fix: use `TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isRunning || !isWindowVisible))` (see TrafficCanvasView.swift)."
                        )

            # 6. no-window-title-matching
            if re.search(r'\.title\s*==\s*"Glaze"', line):
                if not has_valid_exception(line, "no-window-title-matching", rel, lineno):
                    errors.append(
                        f"[no-window-title-matching] {rel}:{lineno}: matching `NSWindow.title == \"Glaze\"` fails because `.navigationTitle(\"\")` clears it.\n"
                        f"  Fix: attach window lifecycle observers via `MainWindowAccessor` in swift-app/Sources/GlazeApp.swift."
                    )

            # 7. typography-floor
            if re.search(r'\.font\(\s*\.caption2?\b', line):
                if not has_valid_exception(line, "typography-floor", rel, lineno):
                    errors.append(
                        f"[typography-floor] {rel}:{lineno}: cramped `.font(.caption)` / `.font(.caption2)` violates Apple Music typography scale.\n"
                        f"  Fix: use `GlazeType.badge` or `GlazeType.secondary` from swift-app/Sources/Theme.swift."
                    )

# 8. toolbar-single-layer-glass
main_view_path = os.path.join(root, "swift-app/Sources/MainView.swift")
if os.path.isfile(main_view_path):
    src = open(main_view_path, encoding="utf-8").read()
    m = re.search(r'\.toolbar\s*\{(.*?)\n\s{32}\}', src, re.S)
    if not m:
        errors.append(
            "[toolbar-single-layer-glass] swift-app/Sources/MainView.swift: `.toolbar` block not found.\n"
            "  Fix: keep the single-layer Liquid Glass toolbar items in swift-app/Sources/MainView.swift."
        )
    else:
        block = m.group(1)
        items = len(re.findall(r'ToolbarItem\s*\(', block))
        hidden = len(re.findall(r'\.sharedBackgroundVisibility\(\.hidden\)', block))
        if items == 0 or items != hidden:
            errors.append(
                f"[toolbar-single-layer-glass] swift-app/Sources/MainView.swift: ToolbarItem count ({items}) != .sharedBackgroundVisibility(.hidden) count ({hidden}).\n"
                f"  Fix: pair every ToolbarItem with `.sharedBackgroundVisibility(.hidden)` and single-layer `.glassEffect(.regular..., in: .capsule)`."
            )
        if ".glassEffect(.regular" not in src:
            errors.append(
                "[toolbar-single-layer-glass] swift-app/Sources/MainView.swift: missing single-layer `.glassEffect(.regular` capsule.\n"
                "  Fix: style toolbar capsules with `.glassEffect(.regular..., in: .capsule)` in swift-app/Sources/MainView.swift."
            )

if errors:
    print(f"FAIL: {len(errors)} check(s) failed:", file=sys.stderr)
    for err in errors:
        print(f"  - {err}", file=sys.stderr)
    sys.exit(1)

print("OK: All 8 static architecture & lint checks passed (zero private strings, single version source, SwiftUI memory/macro/toolbar/typography invariants).")
PY

if [[ "$LINT_ONLY" -eq 1 ]]; then
  echo "==> Lint-only check PASSED."
  exit 0
fi

# Rust toolchain discovery (same portable logic as scripts/build-app.sh)
CARGO_EXTRA=()
if ! command -v cargo >/dev/null 2>&1; then
  for base in "$ROOT/.local" "$ROOT/../.local"; do
    if [[ -x "$base/cargo/bin/cargo" ]]; then
      export CARGO_HOME="${CARGO_HOME:-$base/cargo}"
      export RUSTUP_HOME="${RUSTUP_HOME:-$base/rustup}"
      export PATH="$CARGO_HOME/bin:$PATH"
      CARGO_EXTRA=(--offline)
      break
    fi
  done
fi

if [[ "${CARGO_OFFLINE:-0}" == "1" ]]; then
  CARGO_EXTRA=(--offline)
fi

echo "==> Running Rust core behavior & invariant tests..."
(cd "$ROOT/rust-core" && cargo test "${CARGO_EXTRA[@]}")

if [[ "$(uname -s)" == "Darwin" ]] && command -v swiftc >/dev/null 2>&1; then
  echo "==> Running SwiftUI traffic chart & rate cadence invariant tests..."
  bash "$ROOT/scripts/test-spline.sh"
fi

echo "==> All Glaze checks PASSED."
